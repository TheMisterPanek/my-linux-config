#define _POSIX_C_SOURCE 200809L

#include <cairo.h>
#include <errno.h>
#include <fcntl.h>
#include <gdk/gdk.h>
#include <gtk-layer-shell/gtk-layer-shell.h>
#include <gtk/gtk.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/wait.h>
#include <unistd.h>

typedef struct {
    char name[64];
    int x;
    int y;
    int focused;
} HyprMonitor;

typedef struct {
    GtkWidget *window;
    GtkWidget *darea;
    GdkMonitor *gdk_mon;
    char connector[64];
    int img_w;
    int img_h;
    unsigned char *bgra_data;
    int stride;
    cairo_surface_t *surface;
    int logical_w;
    int logical_h;
    int cached_dev_w;
    int cached_dev_h;
    int cached_scale;
    cairo_surface_t *cached_bright;
    cairo_surface_t *cached_dim;
} MonitorOverlay;

typedef struct {
    MonitorOverlay *monitors;
    int n_monitors;
    int dragging;
    MonitorOverlay *active_mon;
    double start_x;
    double start_y;
    double curr_x;
    double curr_y;
    int has_dirty;
    int dirty_x;
    int dirty_y;
    int dirty_w;
    int dirty_h;
    int exit_code;
} AppState;

static int read_exact(FILE *fp, void *buf, size_t n) {
    unsigned char *p = (unsigned char *)buf;
    size_t got = 0;
    while (got < n) {
        size_t r = fread(p + got, 1, n - got, fp);
        if (r == 0) {
            return -1;
        }
        got += r;
    }
    return 0;
}

static int skip_ppm_ws_and_comments(FILE *fp) {
    int c;
    for (;;) {
        c = fgetc(fp);
        if (c == EOF) {
            return -1;
        }
        if (c == '#') {
            while (c != '\n' && c != EOF) {
                c = fgetc(fp);
            }
            if (c == EOF) {
                return -1;
            }
            continue;
        }
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
            continue;
        }
        ungetc(c, fp);
        return 0;
    }
}

static int read_ppm_int(FILE *fp, int *out) {
    if (skip_ppm_ws_and_comments(fp) < 0) {
        return -1;
    }
    int val = 0;
    int digits = 0;
    for (;;) {
        int c = fgetc(fp);
        if (c >= '0' && c <= '9') {
            val = val * 10 + (c - '0');
            digits++;
        } else {
            if (c != EOF) {
                ungetc(c, fp);
            }
            break;
        }
    }
    if (digits == 0) {
        return -1;
    }
    *out = val;
    return 0;
}

static int capture_ppm_for_output(const char *output_name, MonitorOverlay *m) {
    int pipefd[2];
    if (pipe(pipefd) < 0) {
        return -1;
    }

    pid_t pid = fork();
    if (pid < 0) {
        close(pipefd[0]);
        close(pipefd[1]);
        return -1;
    }

    if (pid == 0) {
        close(pipefd[0]);
        dup2(pipefd[1], STDOUT_FILENO);
        close(pipefd[1]);
        if (output_name && output_name[0] != '\0') {
            execlp("grim", "grim", "-o", output_name, "-t", "ppm", "-", (char *)NULL);
        } else {
            execlp("grim", "grim", "-t", "ppm", "-", (char *)NULL);
        }
        _exit(127);
    }

    close(pipefd[1]);
    FILE *fp = fdopen(pipefd[0], "rb");
    if (!fp) {
        close(pipefd[0]);
        waitpid(pid, NULL, 0);
        return -1;
    }

    char magic[3] = {0};
    if (read_exact(fp, magic, 2) < 0 || magic[0] != 'P' || magic[1] != '6') {
        fclose(fp);
        waitpid(pid, NULL, 0);
        return -1;
    }

    int w = 0, h = 0, maxval = 0;
    if (read_ppm_int(fp, &w) < 0 || read_ppm_int(fp, &h) < 0 || read_ppm_int(fp, &maxval) < 0 ||
        w <= 0 || h <= 0 || maxval != 255) {
        fclose(fp);
        waitpid(pid, NULL, 0);
        return -1;
    }

    /* PPM P6 specifies a single whitespace byte before pixel data. */
    if (fgetc(fp) == EOF) {
        fclose(fp);
        waitpid(pid, NULL, 0);
        return -1;
    }

    size_t rgb_size = (size_t)w * (size_t)h * 3;
    unsigned char *rgb = (unsigned char *)malloc(rgb_size);
    if (!rgb) {
        fclose(fp);
        waitpid(pid, NULL, 0);
        return -1;
    }

    if (read_exact(fp, rgb, rgb_size) < 0) {
        free(rgb);
        fclose(fp);
        waitpid(pid, NULL, 0);
        return -1;
    }

    fclose(fp);
    int status = 0;
    waitpid(pid, &status, 0);
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        free(rgb);
        return -1;
    }

    int stride = cairo_format_stride_for_width(CAIRO_FORMAT_RGB24, w);
    unsigned char *bgra = (unsigned char *)malloc((size_t)stride * (size_t)h);
    if (!bgra) {
        free(rgb);
        return -1;
    }

    for (int y = 0; y < h; y++) {
        const unsigned char *src = rgb + (size_t)y * (size_t)w * 3;
        uint32_t *dst = (uint32_t *)(bgra + (size_t)y * (size_t)stride);
        for (int x = 0; x < w; x++) {
            uint32_t r = src[x * 3 + 0];
            uint32_t g = src[x * 3 + 1];
            uint32_t b = src[x * 3 + 2];
            dst[x] = 0xFF000000u | (r << 16) | (g << 8) | b;
        }
    }
    free(rgb);

    m->img_w = w;
    m->img_h = h;
    m->stride = stride;
    m->bgra_data = bgra;
    m->surface = cairo_image_surface_create_for_data(
        bgra, CAIRO_FORMAT_RGB24, w, h, stride);
    if (cairo_surface_status(m->surface) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(m->surface);
        m->surface = NULL;
        free(bgra);
        m->bgra_data = NULL;
        return -1;
    }
    return 0;
}

static int query_hypr_monitors(HyprMonitor *out, int max_count) {
    FILE *fp = popen("hyprctl -j monitors 2>/dev/null", "r");
    if (!fp) {
        return 0;
    }

    size_t cap = 16384;
    size_t len = 0;
    char *buf = (char *)malloc(cap);
    if (!buf) {
        pclose(fp);
        return 0;
    }

    size_t r;
    while ((r = fread(buf + len, 1, cap - len - 1, fp)) > 0) {
        len += r;
        if (cap - len < 1024) {
            cap *= 2;
            char *nb = (char *)realloc(buf, cap);
            if (!nb) {
                free(buf);
                pclose(fp);
                return 0;
            }
            buf = nb;
        }
    }
    buf[len] = '\0';
    pclose(fp);

    int count = 0;
    const char *p = buf;
    while (count < max_count) {
        const char *name_k = strstr(p, "\"name\":");
        if (!name_k) {
            break;
        }
        const char *q1 = strchr(name_k + 7, '"');
        if (!q1) {
            break;
        }
        q1++;
        const char *q2 = strchr(q1, '"');
        if (!q2) {
            break;
        }

        const char *next_obj = strstr(q2, "\"id\":");
        size_t obj_len = next_obj ? (size_t)(next_obj - name_k) : strlen(name_k);

        /* Skip disabled monitors */
        const char *dis_k = strstr(name_k, "\"disabled\":");
        int disabled = 0;
        if (dis_k && (size_t)(dis_k - name_k) < obj_len) {
            if (strstr(dis_k, "true") && strstr(dis_k, "true") < dis_k + 20) {
                disabled = 1;
            }
        }

        if (!disabled) {
            HyprMonitor hm;
            memset(&hm, 0, sizeof(hm));
            size_t nlen = (size_t)(q2 - q1);
            if (nlen >= sizeof(hm.name)) {
                nlen = sizeof(hm.name) - 1;
            }
            memcpy(hm.name, q1, nlen);
            hm.name[nlen] = '\0';

            const char *xk = strstr(name_k, "\"x\":");
            const char *yk = strstr(name_k, "\"y\":");
            const char *fk = strstr(name_k, "\"focused\":");
            if (xk && (size_t)(xk - name_k) < obj_len) {
                hm.x = atoi(xk + 4);
            }
            if (yk && (size_t)(yk - name_k) < obj_len) {
                hm.y = atoi(yk + 4);
            }
            if (fk && (size_t)(fk - name_k) < obj_len) {
                const char *tv = strstr(fk, "true");
                if (tv && tv < fk + 20) {
                    hm.focused = 1;
                }
            }
            out[count++] = hm;
        }
        p = q2 + 1;
    }

    free(buf);
    return count;
}

static cairo_status_t write_png_to_stdout(void *closure, const unsigned char *data, unsigned int length) {
    (void)closure;
    size_t written = 0;
    while (written < length) {
        size_t w = fwrite(data + written, 1, length - written, stdout);
        if (w == 0) {
            return CAIRO_STATUS_WRITE_ERROR;
        }
        written += w;
    }
    return CAIRO_STATUS_SUCCESS;
}

static void get_clamped_selection(const AppState *st, const MonitorOverlay *m,
                                  double *lx0, double *ly0, double *lw, double *lh) {
    double x0 = fmin(st->start_x, st->curr_x);
    double y0 = fmin(st->start_y, st->curr_y);
    double x1 = fmax(st->start_x, st->curr_x);
    double y1 = fmax(st->start_y, st->curr_y);

    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > m->logical_w) x1 = m->logical_w;
    if (y1 > m->logical_h) y1 = m->logical_h;

    *lx0 = x0;
    *ly0 = y0;
    *lw = x1 - x0;
    *lh = y1 - y0;
}

static void ensure_cached_surfaces(MonitorOverlay *m, int alloc_w, int alloc_h, int dev_scale) {
    int dev_w = alloc_w * dev_scale;
    int dev_h = alloc_h * dev_scale;
    if (m->cached_bright && m->cached_dim &&
        m->cached_dev_w == dev_w && m->cached_dev_h == dev_h && m->cached_scale == dev_scale) {
        return;
    }

    if (m->cached_bright) {
        cairo_surface_destroy(m->cached_bright);
        m->cached_bright = NULL;
    }
    if (m->cached_dim) {
        cairo_surface_destroy(m->cached_dim);
        m->cached_dim = NULL;
    }

    m->cached_bright = cairo_image_surface_create(CAIRO_FORMAT_RGB24, dev_w, dev_h);
    cairo_surface_set_device_scale(m->cached_bright, dev_scale, dev_scale);
    cairo_t *cr = cairo_create(m->cached_bright);
    cairo_scale(cr, (double)alloc_w / m->img_w, (double)alloc_h / m->img_h);
    cairo_set_source_surface(cr, m->surface, 0, 0);
    cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_GOOD);
    cairo_paint(cr);
    cairo_destroy(cr);

    m->cached_dim = cairo_image_surface_create(CAIRO_FORMAT_RGB24, dev_w, dev_h);
    cairo_surface_set_device_scale(m->cached_dim, dev_scale, dev_scale);
    cr = cairo_create(m->cached_dim);
    cairo_set_source_surface(cr, m->cached_bright, 0, 0);
    cairo_paint(cr);
    cairo_set_source_rgba(cr, 0.0, 0.0, 0.0, 0.30);
    cairo_paint(cr);
    cairo_destroy(cr);

    m->cached_dev_w = dev_w;
    m->cached_dev_h = dev_h;
    m->cached_scale = dev_scale;
}

static void compute_dirty_box(const MonitorOverlay *m, double sx, double sy, double sw, double sh,
                              int *dx, int *dy, int *dw, int *dh) {
    /* Include selection border + dimensions badge margin so partial redraws never leave artifacts. */
    int pad_x = 140;
    int pad_y = 48;
    int x0 = (int)floor(sx) - pad_x;
    int y0 = (int)floor(sy) - pad_y;
    int x1 = (int)ceil(sx + sw) + pad_x;
    int y1 = (int)ceil(sy + sh) + pad_y;
    if (x0 < 0) x0 = 0;
    if (y0 < 0) y0 = 0;
    if (x1 > m->logical_w) x1 = m->logical_w;
    if (y1 > m->logical_h) y1 = m->logical_h;
    *dx = x0;
    *dy = y0;
    *dw = (x1 > x0) ? (x1 - x0) : 0;
    *dh = (y1 > y0) ? (y1 - y0) : 0;
}

static void queue_selection_redraw(AppState *st, MonitorOverlay *m) {
    double sx = 0, sy = 0, sw = 0, sh = 0;
    get_clamped_selection(st, m, &sx, &sy, &sw, &sh);
    int nx = 0, ny = 0, nw = 0, nh = 0;
    compute_dirty_box(m, sx, sy, sw, sh, &nx, &ny, &nw, &nh);

    if (st->has_dirty && st->dirty_w > 0 && st->dirty_h > 0) {
        int ux0 = (nx < st->dirty_x) ? nx : st->dirty_x;
        int uy0 = (ny < st->dirty_y) ? ny : st->dirty_y;
        int ux1 = ((nx + nw) > (st->dirty_x + st->dirty_w)) ? (nx + nw) : (st->dirty_x + st->dirty_w);
        int uy1 = ((ny + nh) > (st->dirty_y + st->dirty_h)) ? (ny + nh) : (st->dirty_y + st->dirty_h);
        gtk_widget_queue_draw_area(m->darea, ux0, uy0, ux1 - ux0, uy1 - uy0);
    } else {
        gtk_widget_queue_draw_area(m->darea, nx, ny, nw, nh);
    }

    st->has_dirty = 1;
    st->dirty_x = nx;
    st->dirty_y = ny;
    st->dirty_w = nw;
    st->dirty_h = nh;
}

static gboolean on_draw(GtkWidget *widget, cairo_t *cr, gpointer user_data) {
    AppState *st = (AppState *)user_data;
    MonitorOverlay *m = NULL;
    for (int i = 0; i < st->n_monitors; i++) {
        if (st->monitors[i].darea == widget) {
            m = &st->monitors[i];
            break;
        }
    }
    if (!m || !m->surface) {
        return FALSE;
    }

    int alloc_w = gtk_widget_get_allocated_width(widget);
    int alloc_h = gtk_widget_get_allocated_height(widget);
    if (alloc_w <= 0 || alloc_h <= 0) {
        return FALSE;
    }
    m->logical_w = alloc_w;
    m->logical_h = alloc_h;

    int dev_scale = gtk_widget_get_scale_factor(widget);
    if (dev_scale < 1) {
        dev_scale = 1;
    }
    ensure_cached_surfaces(m, alloc_w, alloc_h, dev_scale);

    /* Fast 1:1 device-pixel copy of the dimmed background */
    cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
    cairo_set_source_surface(cr, m->cached_dim, 0, 0);
    cairo_paint(cr);
    cairo_set_operator(cr, CAIRO_OPERATOR_OVER);

    double sx = 0, sy = 0, sw = 0, sh = 0;
    int has_sel = (st->dragging && st->active_mon == m);
    if (has_sel) {
        get_clamped_selection(st, m, &sx, &sy, &sw, &sh);
    }

    if (has_sel && sw >= 1 && sh >= 1) {
        /* Fast 1:1 device-pixel copy of the bright selection interior */
        cairo_save(cr);
        cairo_rectangle(cr, sx, sy, sw, sh);
        cairo_clip(cr);
        cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
        cairo_set_source_surface(cr, m->cached_bright, 0, 0);
        cairo_paint(cr);
        cairo_restore(cr);

        /* Dark outer hairline for contrast on light backgrounds */
        cairo_save(cr);
        cairo_set_source_rgba(cr, 0.05, 0.06, 0.10, 0.75);
        cairo_set_line_width(cr, 2.5);
        cairo_rectangle(cr, sx, sy, sw, sh);
        cairo_stroke(cr);

        /* Primary Tokyo-Night blue border matching Hyprland theme */
        cairo_set_source_rgba(cr, 0.478, 0.635, 0.969, 0.98);
        cairo_set_line_width(cr, 1.5);
        cairo_rectangle(cr, sx, sy, sw, sh);
        cairo_stroke(cr);

        /* Dimensions label in actual output pixels */
        int pw = (int)llround(sw * m->img_w / (double)alloc_w);
        int ph = (int)llround(sh * m->img_h / (double)alloc_h);
        char label[64];
        snprintf(label, sizeof(label), "%d × %d", pw, ph);

        cairo_select_font_face(cr, "sans-serif", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_BOLD);
        cairo_set_font_size(cr, 12.0);
        cairo_text_extents_t ext;
        cairo_text_extents(cr, label, &ext);

        double pad_x = 7.0;
        double pad_y = 4.0;
        double box_w = ext.width + pad_x * 2.0;
        double box_h = ext.height + pad_y * 2.0;
        double bx = sx + sw - box_w;
        double by = sy + sh + 6.0;
        if (bx < 4.0) bx = sx;
        if (bx + box_w > alloc_w - 4.0) bx = alloc_w - box_w - 4.0;
        if (by + box_h > alloc_h - 4.0) {
            by = sy - box_h - 6.0;
            if (by < 4.0) by = sy + 6.0;
        }

        double r = 4.0;
        cairo_new_sub_path(cr);
        cairo_arc(cr, bx + box_w - r, by + r, r, -G_PI / 2.0, 0);
        cairo_arc(cr, bx + box_w - r, by + box_h - r, r, 0, G_PI / 2.0);
        cairo_arc(cr, bx + r, by + box_h - r, r, G_PI / 2.0, G_PI);
        cairo_arc(cr, bx + r, by + r, r, G_PI, 3.0 * G_PI / 2.0);
        cairo_close_path(cr);
        cairo_set_source_rgba(cr, 0.10, 0.11, 0.15, 0.85);
        cairo_fill(cr);

        cairo_set_source_rgba(cr, 0.90, 0.93, 1.0, 0.98);
        cairo_move_to(cr, bx + pad_x - ext.x_bearing, by + pad_y - ext.y_bearing);
        cairo_show_text(cr, label);
        cairo_restore(cr);
    }

    return FALSE;
}

static void on_realize(GtkWidget *widget, gpointer user_data) {
    (void)user_data;
    GdkWindow *win = gtk_widget_get_window(widget);
    if (win) {
        GdkDisplay *display = gdk_window_get_display(win);
        GdkCursor *cursor = gdk_cursor_new_from_name(display, "crosshair");
        if (cursor) {
            gdk_window_set_cursor(win, cursor);
            g_object_unref(cursor);
        }
    }
}

static gboolean on_button_press(GtkWidget *widget, GdkEventButton *ev, gpointer user_data) {
    AppState *st = (AppState *)user_data;
    if (ev->button == 3) {
        st->exit_code = 1;
        gtk_main_quit();
        return TRUE;
    }
    if (ev->button != 1) {
        return FALSE;
    }

    for (int i = 0; i < st->n_monitors; i++) {
        if (st->monitors[i].darea == widget) {
            st->active_mon = &st->monitors[i];
            st->dragging = 1;
            st->has_dirty = 0;
            st->start_x = ev->x;
            st->start_y = ev->y;
            st->curr_x = ev->x;
            st->curr_y = ev->y;
            queue_selection_redraw(st, st->active_mon);
            return TRUE;
        }
    }
    return FALSE;
}

static gboolean on_motion_notify(GtkWidget *widget, GdkEventMotion *ev, gpointer user_data) {
    AppState *st = (AppState *)user_data;
    if (!st->dragging || !st->active_mon || st->active_mon->darea != widget) {
        return FALSE;
    }
    st->curr_x = ev->x;
    st->curr_y = ev->y;
    queue_selection_redraw(st, st->active_mon);
    return TRUE;
}

static gboolean on_button_release(GtkWidget *widget, GdkEventButton *ev, gpointer user_data) {
    (void)widget;
    AppState *st = (AppState *)user_data;
    if (ev->button != 1 || !st->dragging || !st->active_mon) {
        return FALSE;
    }

    st->curr_x = ev->x;
    st->curr_y = ev->y;
    MonitorOverlay *m = st->active_mon;

    double lx0, ly0, lw, lh;
    get_clamped_selection(st, m, &lx0, &ly0, &lw, &lh);
    st->dragging = 0;

    int px0 = (int)llround(lx0 * m->img_w / (double)m->logical_w);
    int py0 = (int)llround(ly0 * m->img_h / (double)m->logical_h);
    int px1 = (int)llround((lx0 + lw) * m->img_w / (double)m->logical_w);
    int py1 = (int)llround((ly0 + lh) * m->img_h / (double)m->logical_h);

    if (px0 < 0) px0 = 0;
    if (py0 < 0) py0 = 0;
    if (px1 > m->img_w) px1 = m->img_w;
    if (py1 > m->img_h) py1 = m->img_h;

    int pw = px1 - px0;
    int ph = py1 - py0;
    if (pw < 3 || ph < 3) {
        st->exit_code = 1;
        gtk_main_quit();
        return TRUE;
    }

    /* Hide overlay immediately so the desktop unfreezes as we encode PNG */
    for (int i = 0; i < st->n_monitors; i++) {
        gtk_widget_hide(st->monitors[i].window);
    }
    while (gtk_events_pending()) {
        gtk_main_iteration();
    }
    gdk_display_flush(gdk_display_get_default());

    cairo_surface_t *crop = cairo_image_surface_create(CAIRO_FORMAT_RGB24, pw, ph);
    if (cairo_surface_status(crop) != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy(crop);
        st->exit_code = 1;
        gtk_main_quit();
        return TRUE;
    }

    unsigned char *dst_data = cairo_image_surface_get_data(crop);
    int dst_stride = cairo_image_surface_get_stride(crop);
    for (int y = 0; y < ph; y++) {
        const unsigned char *src_row = m->bgra_data + (size_t)(py0 + y) * (size_t)m->stride + (size_t)px0 * 4;
        unsigned char *dst_row = dst_data + (size_t)y * (size_t)dst_stride;
        memcpy(dst_row, src_row, (size_t)pw * 4);
    }
    cairo_surface_mark_dirty(crop);

    cairo_status_t wst = cairo_surface_write_to_png_stream(crop, write_png_to_stdout, NULL);
    fflush(stdout);
    cairo_surface_destroy(crop);

    st->exit_code = (wst == CAIRO_STATUS_SUCCESS) ? 0 : 1;
    gtk_main_quit();
    return TRUE;
}

static gboolean on_key_press(GtkWidget *widget, GdkEventKey *ev, gpointer user_data) {
    (void)widget;
    AppState *st = (AppState *)user_data;
    if (ev->keyval == GDK_KEY_Escape || ev->keyval == GDK_KEY_q || ev->keyval == GDK_KEY_Q) {
        st->exit_code = 1;
        gtk_main_quit();
        return TRUE;
    }
    return FALSE;
}

int main(int argc, char **argv) {
    const char *runtime_dir = getenv("XDG_RUNTIME_DIR");
    if (!runtime_dir) {
        runtime_dir = "/tmp";
    }
    char lock_path[256];
    snprintf(lock_path, sizeof(lock_path), "%s/freeze-shot.lock", runtime_dir);
    int lock_fd = open(lock_path, O_CREAT | O_RDWR, 0600);
    if (lock_fd >= 0) {
        if (flock(lock_fd, LOCK_EX | LOCK_NB) < 0) {
            close(lock_fd);
            return 1;
        }
    }

    gtk_init(&argc, &argv);

    GdkDisplay *display = gdk_display_get_default();
    if (!display) {
        return 1;
    }

    int n_mon = gdk_display_get_n_monitors(display);
    if (n_mon <= 0) {
        return 1;
    }

    HyprMonitor hmons[16];
    int n_hmons = 0;
    if (n_mon > 1) {
        n_hmons = query_hypr_monitors(hmons, 16);
    }

    AppState st;
    memset(&st, 0, sizeof(st));
    st.n_monitors = n_mon;
    st.exit_code = 1;
    st.monitors = (MonitorOverlay *)calloc((size_t)n_mon, sizeof(MonitorOverlay));
    if (!st.monitors) {
        return 1;
    }

    /* Capture all monitors first so the entire screen freezes at the same instant. */
    for (int i = 0; i < n_mon; i++) {
        MonitorOverlay *m = &st.monitors[i];
        m->gdk_mon = gdk_display_get_monitor(display, i);
        GdkRectangle geom;
        gdk_monitor_get_geometry(m->gdk_mon, &geom);
        m->logical_w = geom.width;
        m->logical_h = geom.height;

        if (n_mon > 1 && n_hmons > 0) {
            for (int j = 0; j < n_hmons; j++) {
                if (hmons[j].x == geom.x && hmons[j].y == geom.y) {
                    snprintf(m->connector, sizeof(m->connector), "%s", hmons[j].name);
                    break;
                }
            }
        }

        if (capture_ppm_for_output(m->connector, m) < 0) {
            for (int k = 0; k <= i; k++) {
                if (st.monitors[k].surface) cairo_surface_destroy(st.monitors[k].surface);
                free(st.monitors[k].bgra_data);
            }
            free(st.monitors);
            return 1;
        }
    }

    for (int i = 0; i < n_mon; i++) {
        MonitorOverlay *m = &st.monitors[i];
        GtkWidget *win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
        m->window = win;

        gtk_layer_init_for_window(GTK_WINDOW(win));
        gtk_layer_set_monitor(GTK_WINDOW(win), m->gdk_mon);
        gtk_layer_set_layer(GTK_WINDOW(win), GTK_LAYER_SHELL_LAYER_OVERLAY);
        gtk_layer_set_exclusive_zone(GTK_WINDOW(win), -1);
        gtk_layer_set_namespace(GTK_WINDOW(win), "screenshot-freeze");
        gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_LEFT, TRUE);
        gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_RIGHT, TRUE);
        gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_TOP, TRUE);
        gtk_layer_set_anchor(GTK_WINDOW(win), GTK_LAYER_SHELL_EDGE_BOTTOM, TRUE);
        gtk_layer_set_keyboard_mode(GTK_WINDOW(win), GTK_LAYER_SHELL_KEYBOARD_MODE_EXCLUSIVE);

        gtk_widget_set_app_paintable(win, TRUE);

        GtkWidget *darea = gtk_drawing_area_new();
        m->darea = darea;
        gtk_widget_add_events(darea,
                              GDK_BUTTON_PRESS_MASK |
                              GDK_BUTTON_RELEASE_MASK |
                              GDK_POINTER_MOTION_MASK);

        g_signal_connect(darea, "realize", G_CALLBACK(on_realize), &st);
        g_signal_connect(darea, "draw", G_CALLBACK(on_draw), &st);
        g_signal_connect(darea, "button-press-event", G_CALLBACK(on_button_press), &st);
        g_signal_connect(darea, "motion-notify-event", G_CALLBACK(on_motion_notify), &st);
        g_signal_connect(darea, "button-release-event", G_CALLBACK(on_button_release), &st);
        g_signal_connect(win, "key-press-event", G_CALLBACK(on_key_press), &st);

        gtk_container_add(GTK_CONTAINER(win), darea);
        gtk_widget_show_all(win);
    }

    gtk_main();

    for (int i = 0; i < st.n_monitors; i++) {
        if (st.monitors[i].cached_bright) {
            cairo_surface_destroy(st.monitors[i].cached_bright);
        }
        if (st.monitors[i].cached_dim) {
            cairo_surface_destroy(st.monitors[i].cached_dim);
        }
        if (st.monitors[i].surface) {
            cairo_surface_destroy(st.monitors[i].surface);
        }
        free(st.monitors[i].bgra_data);
    }
    free(st.monitors);

    if (lock_fd >= 0) {
        flock(lock_fd, LOCK_UN);
        close(lock_fd);
    }

    return st.exit_code;
}
