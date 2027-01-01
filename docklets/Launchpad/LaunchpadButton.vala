//
// Copyright (C) 2026 Plank Reloaded Developers
//
// This file is part of Plank.
//
// Plank is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Plank is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

namespace Docky {
  /**
   * An application's icon alone, on a card or among those used last. A click
   * launches it, and a right click asks for its menu.
   */
  class LaunchpadButton : Gtk.Button {
    public GLib.DesktopAppInfo info { get; construct; }

    public signal void launched (GLib.DesktopAppInfo info);
    public signal void menu_requested (GLib.DesktopAppInfo info, Gdk.EventButton event);

    public LaunchpadButton (GLib.DesktopAppInfo info, int icon_size) {
      GLib.Object (info: info);

      add (LaunchpadCard.create_image (info, icon_size));
      relief = Gtk.ReliefStyle.NONE;
      tooltip_text = info.get_display_name ();
      get_accessible ().set_name (info.get_display_name ());
    }

    public override void clicked () {
      launched (info);
    }

    public override bool button_press_event (Gdk.EventButton event) {
      if (event.button != Gdk.BUTTON_SECONDARY)
        return base.button_press_event (event);

      menu_requested (info, event);
      return Gdk.EVENT_STOP;
    }
  }
}
