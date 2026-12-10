#!/usr/bin/env python3
"""Shared wal theme and reusable Textual menu widgets for Waybar TUI popups."""

from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

from rich.text import Text
from textual import events
from textual.app import App, ComposeResult
from textual.binding import Binding
from textual.containers import Vertical
from textual.widgets import Static


@dataclass(frozen=True)
class WalPalette:
    """Colors derived from pywal cache with Tokyo Night fallbacks."""

    bg: str
    fg: str
    accent: str
    bg_hl: str
    bg_hover: str
    dim: str


@dataclass(frozen=True)
class MenuItemSpec:
    """Descriptor for a single row in a TUI popup menu."""

    action_id: str
    icon: str
    icon_color: str
    label: str
    badge: tuple[str, str] | None = None


def mix_hex(c1: str, c2: str, t: float) -> str:
    """Linearly interpolate between two #RRGGBB colors."""
    c1 = c1.lstrip("#")
    c2 = c2.lstrip("#")
    r = int(int(c1[0:2], 16) * (1 - t) + int(c2[0:2], 16) * t)
    g = int(int(c1[2:4], 16) * (1 - t) + int(c2[2:4], 16) * t)
    b = int(int(c1[4:6], 16) * (1 - t) + int(c2[4:6], 16) * t)
    return f"#{r:02x}{g:02x}{b:02x}"


def load_wal_palette() -> WalPalette:
    """Load wal background, foreground, and accent colors from ~/.cache/wal/colors.sh."""
    bg = "#1a1b26"
    fg = "#c0caf5"
    accent = "#7aa2f7"
    wal_file = Path.home() / ".cache" / "wal" / "colors.sh"
    if wal_file.is_file():
        text = wal_file.read_text(encoding="utf-8", errors="ignore")
        for sh_key, target in (("background", "bg"), ("foreground", "fg"), ("color4", "accent")):
            match = re.search(rf"^{sh_key}=['\"]?(#[0-9a-fA-F]{{6}})['\"]?", text, re.MULTILINE)
            if match:
                if target == "bg":
                    bg = match.group(1)
                elif target == "fg":
                    fg = match.group(1)
                else:
                    accent = match.group(1)
    return WalPalette(
        bg=bg,
        fg=fg,
        accent=accent,
        bg_hl=mix_hex(bg, fg, 0.14),
        bg_hover=mix_hex(bg, fg, 0.22),
        dim=mix_hex(bg, fg, 0.48),
    )


class MenuRow(Static):
    """Single hoverable, clickable, keyboard-selectable menu item."""

    def __init__(
        self,
        spec: MenuItemSpec,
        palette: WalPalette,
        index: int,
        row_width: int = 23,
    ) -> None:
        super().__init__(id=f"row-{spec.action_id}", classes="menu-row")
        self.spec = spec
        self.palette = palette
        self.index = index
        self.row_width = row_width
        self.selected = False

    def set_selected(self, selected: bool) -> None:
        self.selected = selected
        self.set_class(selected, "-selected")
        self._render_line()

    def on_mount(self) -> None:
        self._render_line()

    def _render_line(self) -> None:
        p = self.palette
        pointer = "▸ " if self.selected else "  "
        line = Text()
        line.append(pointer, style=f"bold {p.accent}" if self.selected else p.dim)
        line.append(f"{self.spec.icon}  ", style=self.spec.icon_color)
        line.append(
            self.spec.label,
            style=f"bold {p.accent}" if self.selected else p.fg,
        )
        if self.spec.badge:
            badge_text, badge_color = self.spec.badge
            pad = max(2, self.row_width - len(self.spec.label) - len(badge_text))
            line.append(" " * pad)
            line.append(badge_text, style=badge_color)
        else:
            hint = str(self.index + 1)
            pad = max(2, self.row_width - len(self.spec.label) - len(hint))
            line.append(" " * pad)
            line.append(hint, style=p.dim)
        self.update(line)

    def on_enter(self, _event: events.Enter) -> None:
        if isinstance(self.app, BaseMenuPopupApp):
            self.app.select_index(self.index)

    def on_click(self, event: events.Click) -> None:
        event.stop()
        if event.button == 1:
            self.app.exit(self.spec.action_id)
        elif event.button == 3:
            self.app.exit(None)


class BaseMenuPopupApp(App[str | None]):
    """Reusable Textual single-select menu popup with hover, click, and number hotkeys."""

    BINDINGS = [
        Binding("up,k", "move_up", "Up", show=False),
        Binding("down,j", "move_down", "Down", show=False),
        Binding("enter,space", "activate", "Select", show=False),
        Binding("escape,q", "quit_menu", "Close", show=False),
        Binding("1", "pick(0)", show=False),
        Binding("2", "pick(1)", show=False),
        Binding("3", "pick(2)", show=False),
        Binding("4", "pick(3)", show=False),
        Binding("5", "pick(4)", show=False),
        Binding("6", "pick(5)", show=False),
        Binding("7", "pick(6)", show=False),
    ]

    def __init__(
        self,
        title: str,
        items: list[MenuItemSpec],
        subtitle: str | None = None,
        row_width: int = 23,
    ) -> None:
        self.palette = load_wal_palette()
        self.popup_title = title
        self.items = items
        self.subtitle = subtitle
        self.row_width = row_width
        self.rows: list[MenuRow] = []
        self.cursor = 0
        super().__init__()

    @property
    def css(self) -> str:
        p = self.palette
        return f"""
        Screen {{
            background: transparent;
            align: center middle;
        }}
        #menu-box {{
            width: 100%;
            height: 100%;
            background: transparent;
            border: round {p.accent};
            border-title-color: {p.accent};
            border-title-style: bold;
            padding: 1 1;
        }}
        #menu-subtitle {{
            width: 100%;
            height: 1;
            padding: 0 1;
            margin-bottom: 1;
            color: {p.dim};
        }}
        .menu-row {{
            width: 100%;
            height: 1;
            padding: 0 1;
            background: transparent;
        }}
        .menu-row.-selected {{
            background: {p.bg_hl};
        }}
        .menu-row:hover {{
            background: {p.bg_hover};
        }}
        """

    def get_css_variables(self) -> dict[str, str]:
        variables = super().get_css_variables()
        variables["background"] = self.palette.bg
        return variables

    def compose(self) -> ComposeResult:
        self.rows = [
            MenuRow(spec=item, palette=self.palette, index=idx, row_width=self.row_width)
            for idx, item in enumerate(self.items)
        ]
        children: list[Static] = []
        if self.subtitle:
            children.append(Static(self.subtitle, id="menu-subtitle"))
        children.extend(self.rows)
        box = Vertical(*children, id="menu-box")
        box.border_title = f" {self.popup_title} "
        yield box

    def on_mount(self) -> None:
        self.stylesheet.add_source(self.css)
        self.stylesheet.parse()
        self.stylesheet.update(self)
        self.select_index(0)

    def select_index(self, index: int) -> None:
        if not self.rows:
            return
        self.cursor = index % len(self.rows)
        for idx, row in enumerate(self.rows):
            row.set_selected(idx == self.cursor)

    def action_move_up(self) -> None:
        self.select_index(self.cursor - 1)

    def action_move_down(self) -> None:
        self.select_index(self.cursor + 1)

    def action_activate(self) -> None:
        if self.rows:
            self.exit(self.rows[self.cursor].spec.action_id)

    def action_pick(self, index: int) -> None:
        if 0 <= index < len(self.rows):
            self.exit(self.rows[index].spec.action_id)

    def action_quit_menu(self) -> None:
        self.exit(None)
