#!/usr/bin/env python3
"""Interactive cliphist clipboard manager popup powered by Textual."""

from __future__ import annotations

import os
import subprocess
from dataclasses import dataclass

from textual import events, on
from textual.app import App, ComposeResult
from textual.binding import Binding
from textual.containers import Horizontal, Vertical, VerticalScroll
from textual.widgets import Input, OptionList, Static
from textual.widgets.option_list import Option

from tui_theme import load_wal_palette


@dataclass(frozen=True)
class ClipEntry:
    """Single item from cliphist list."""

    entry_id: str
    summary: str

    @property
    def is_binary(self) -> bool:
        return self.summary.startswith("[[ binary data ")


def _load_entries(limit: int = 150) -> list[ClipEntry]:
    res = subprocess.run(
        ["cliphist", "list"],
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    entries: list[ClipEntry] = []
    for raw in res.stdout.splitlines():
        if "\t" not in raw:
            continue
        entry_id, summary = raw.split("\t", 1)
        entries.append(ClipEntry(entry_id=entry_id, summary=summary))
        if len(entries) >= limit:
            break
    return entries


def _decode_bytes(entry_id: str) -> bytes:
    res = subprocess.run(
        ["cliphist", "decode", entry_id],
        capture_output=True,
        check=False,
    )
    return res.stdout


TERMINAL_CLASSES = {
    "kitty",
    "alacritty",
    "foot",
    "wezterm",
    "org.wezfurlong.wezterm",
    "com.mitchellh.ghostty",
    "ghostty",
    "konsole",
    "xterm",
}


def _copy_entry(entry_id: str) -> bool:
    raw = _decode_bytes(entry_id)
    if not raw:
        return False
    proc = subprocess.Popen(
        ["wl-copy"],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    if proc.stdin is not None:
        proc.stdin.write(raw)
        proc.stdin.close()
    proc.wait(timeout=2)
    return True


def _schedule_paste() -> None:
    """Wait for the popup window to close, then paste into the previously focused window."""
    helper = """
import json, subprocess, time
terms = %r
for _ in range(15):
    time.sleep(0.05)
    res = subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True, text=True, check=False)
    try:
        win = json.loads(res.stdout or "{}")
    except json.JSONDecodeError:
        continue
    addr = win.get("address") or ""
    title = win.get("title") or ""
    if not addr or title.startswith("tui-popup-"):
        continue
    cls = (win.get("class") or "").lower()
    mods = "CTRL SHIFT" if cls in terms else "CTRL"
    subprocess.run(
        ["hyprctl", "dispatch", f'hl.dsp.send_shortcut({{ mods = "{mods}", key = "code:55", window = "address:{addr}" }})'],
        check=False,
    )
    break
""" % (sorted(TERMINAL_CLASSES),)
    subprocess.Popen(
        ["python3", "-c", helper],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


def _delete_entry(entry: ClipEntry) -> None:
    line = f"{entry.entry_id}\t{entry.summary}\n".encode("utf-8", errors="replace")
    subprocess.run(["cliphist", "delete"], input=line, check=False)


class ClipboardApp(App[str | None]):
    """Floating cliphist search, preview, copy, and delete TUI."""

    BINDINGS = [
        Binding("escape", "quit_menu", "Close", show=False, priority=True),
        Binding("up", "move_up", "Up", show=False, priority=True),
        Binding("down", "move_down", "Down", show=False, priority=True),
        Binding("enter", "copy_selected", "Copy", show=False, priority=True),
        Binding("ctrl+d,delete", "delete_selected", "Delete", show=False, priority=True),
    ]

    def __init__(self, entries: list[ClipEntry] | None = None) -> None:
        self.palette = load_wal_palette()
        self.all_entries = _load_entries() if entries is None else entries
        self.filtered: list[ClipEntry] = list(self.all_entries)
        self._preview_cache: dict[str, str] = {}
        super().__init__()

    @property
    def css(self) -> str:
        p = self.palette
        return f"""
        Screen {{
            background: transparent;
        }}
        #clip-box {{
            width: 100%;
            height: 100%;
            background: transparent;
            border: round {p.accent};
            border-title-color: {p.accent};
            border-title-style: bold;
            padding: 0 1;
        }}
        #clip-search {{
            height: 3;
            margin: 0 0 1 0;
            background: {p.bg_hl};
            color: {p.fg};
            border: tall {p.dim};
        }}
        #clip-search:focus {{
            border: tall {p.accent};
        }}
        #clip-body {{
            height: 1fr;
        }}
        #clip-list {{
            width: 52%;
            height: 100%;
            background: transparent;
            border: none;
            color: {p.fg};
        }}
        #clip-list > .option-list--option-highlighted {{
            background: {p.bg_hl};
            color: {p.accent};
            text-style: bold;
        }}
        #clip-list > .option-list--option-hover {{
            background: {p.bg_hover};
        }}
        #clip-preview-wrap {{
            width: 48%;
            height: 100%;
            border-left: solid {p.dim};
            padding: 0 1;
            background: transparent;
        }}
        #clip-preview {{
            width: 100%;
            color: {p.fg};
        }}
        #clip-footer {{
            height: 1;
            color: {p.dim};
            padding-top: 0;
        }}
        """

    def get_css_variables(self) -> dict[str, str]:
        variables = super().get_css_variables()
        variables["background"] = self.palette.bg
        return variables

    def compose(self) -> ComposeResult:
        box = Vertical(
            Input(placeholder="Filter clipboard...", id="clip-search"),
            Horizontal(
                OptionList(id="clip-list"),
                VerticalScroll(Static("", id="clip-preview"), id="clip-preview-wrap"),
                id="clip-body",
            ),
            Static("Enter/Click: copy   Ctrl+D/Del: delete   Esc: close", id="clip-footer"),
            id="clip-box",
        )
        box.border_title = " 󰅌 Clipboard "
        yield box

    def on_mount(self) -> None:
        self.stylesheet.add_source(self.css)
        self.stylesheet.parse()
        self.stylesheet.update(self)
        self._populate_list()
        self.query_one("#clip-search", Input).focus()

    def _populate_list(self) -> None:
        opt_list = self.query_one("#clip-list", OptionList)
        opt_list.clear_options()
        for entry in self.filtered:
            label = entry.summary.replace("\n", " ↵ ")
            if len(label) > 36:
                label = label[:35] + "…"
            opt_list.add_option(Option(label, id=entry.entry_id))
        if self.filtered:
            opt_list.highlighted = 0
            self._update_preview(self.filtered[0])
        else:
            self.query_one("#clip-preview", Static).update("No clipboard entries")

    def _update_preview(self, entry: ClipEntry) -> None:
        preview_widget = self.query_one("#clip-preview", Static)
        if entry.is_binary:
            preview_widget.update(f"[Image / binary item]\n\n{entry.summary}")
            return
        cached = self._preview_cache.get(entry.entry_id)
        if cached is None:
            raw = _decode_bytes(entry.entry_id)
            cached = raw.decode("utf-8", errors="replace") if raw else entry.summary
            if len(cached) > 4000:
                cached = cached[:4000] + "\n…(truncated)"
            self._preview_cache[entry.entry_id] = cached
        preview_widget.update(cached)

    @on(Input.Changed, "#clip-search")
    def _on_search_changed(self, event: Input.Changed) -> None:
        needle = event.value.strip().lower()
        if not needle:
            self.filtered = list(self.all_entries)
        else:
            self.filtered = [e for e in self.all_entries if needle in e.summary.lower()]
        self._populate_list()

    @on(OptionList.OptionHighlighted, "#clip-list")
    def _on_option_highlighted(self, event: OptionList.OptionHighlighted) -> None:
        if 0 <= event.option_index < len(self.filtered):
            self._update_preview(self.filtered[event.option_index])

    @on(OptionList.OptionSelected, "#clip-list")
    def _on_option_selected(self, event: OptionList.OptionSelected) -> None:
        if 0 <= event.option_index < len(self.filtered):
            self.exit(self.filtered[event.option_index].entry_id)

    def on_click(self, event: events.Click) -> None:
        if event.button == 3:
            event.stop()
            self.exit(None)

    def action_move_up(self) -> None:
        opt_list = self.query_one("#clip-list", OptionList)
        if not self.filtered:
            return
        idx = 0 if opt_list.highlighted is None else (opt_list.highlighted - 1) % len(self.filtered)
        opt_list.highlighted = idx

    def action_move_down(self) -> None:
        opt_list = self.query_one("#clip-list", OptionList)
        if not self.filtered:
            return
        idx = 0 if opt_list.highlighted is None else (opt_list.highlighted + 1) % len(self.filtered)
        opt_list.highlighted = idx

    def action_copy_selected(self) -> None:
        opt_list = self.query_one("#clip-list", OptionList)
        idx = opt_list.highlighted
        if idx is not None and 0 <= idx < len(self.filtered):
            self.exit(self.filtered[idx].entry_id)

    def action_delete_selected(self) -> None:
        opt_list = self.query_one("#clip-list", OptionList)
        idx = opt_list.highlighted
        if idx is None or not (0 <= idx < len(self.filtered)):
            return
        entry = self.filtered[idx]
        _delete_entry(entry)
        self.all_entries = [e for e in self.all_entries if e.entry_id != entry.entry_id]
        self.filtered = [e for e in self.filtered if e.entry_id != entry.entry_id]
        self._preview_cache.pop(entry.entry_id, None)
        self._populate_list()
        if self.filtered:
            opt_list.highlighted = min(idx, len(self.filtered) - 1)

    def action_quit_menu(self) -> None:
        self.exit(None)


def main() -> None:
    os.environ.setdefault("COLORTERM", "truecolor")
    selected_id = ClipboardApp().run()
    if selected_id and _copy_entry(selected_id):
        _schedule_paste()


if __name__ == "__main__":
    main()
