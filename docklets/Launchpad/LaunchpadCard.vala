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
   * A group's card: its first applications as large icons, and the others as
   * small ones in the last place, which opens the whole group.
   */
  class LaunchpadCard : Gtk.FlowBoxChild {
    const int LARGE_SIZE = 64;
    const int SMALL_SIZE = 28;

    public signal void launched (GLib.DesktopAppInfo info);
    public signal void opened ();
    public signal void menu_requested (GLib.DesktopAppInfo info, Gdk.EventButton event);

    public LaunchpadCard (string name, Gee.List<LaunchpadTile> tiles) {
      can_focus = false;

      var grid = new Gtk.Grid ();
      grid.row_homogeneous = true;
      grid.column_homogeneous = true;
      grid.row_spacing = 6;
      grid.column_spacing = 6;
      grid.get_style_context ().add_class ("card");

      var large = (tiles.size > 4 ? 3 : tiles.size);
      for (var i = 0; i < large; i++) {
        var button = new LaunchpadButton (tiles[i].info, LARGE_SIZE);
        button.set_size_request (LARGE_SIZE + 20, LARGE_SIZE + 20);
        button.launched.connect ((info) => launched (info));
        button.menu_requested.connect ((info, event) => menu_requested (info, event));
        grid.attach (button, i % 2, i / 2);
      }

      if (tiles.is_empty) {
        var hint = new Gtk.Label (_("Right-click an application to add it here"));
        hint.wrap = true;
        hint.justify = Gtk.Justification.CENTER;
        hint.max_width_chars = 16;
        hint.width_chars = 16;
        hint.set_size_request (2 * (LARGE_SIZE + 20) + 6, 2 * (LARGE_SIZE + 20) + 6);
        hint.get_style_context ().add_class ("hint");
        grid.attach (hint, 0, 0, 2, 2);
      } else if (large < tiles.size) {
        var more = new Gtk.Grid ();
        more.row_spacing = more.column_spacing = 6;
        more.halign = more.valign = Gtk.Align.CENTER;
        for (var i = large; i < int.min (tiles.size, large + 4); i++)
          more.attach (create_image (tiles[i].info, SMALL_SIZE), (i - large) % 2, (i - large) / 2);

        var button = new Gtk.Button ();
        button.add (more);
        button.relief = Gtk.ReliefStyle.NONE;
        button.set_size_request (LARGE_SIZE + 20, LARGE_SIZE + 20);
        button.tooltip_text = name;
        button.get_accessible ().set_name (name);
        button.clicked.connect (() => opened ());
        grid.attach (button, 1, 1);
      } else {
        // Keeps the places of the icons that are missing
        for (var i = large; i < 4; i++) {
          var empty = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
          empty.set_size_request (LARGE_SIZE + 20, LARGE_SIZE + 20);
          grid.attach (empty, i % 2, i / 2);
        }
      }

      var title = new Gtk.Button.with_label (name);
      title.relief = Gtk.ReliefStyle.NONE;
      title.halign = Gtk.Align.CENTER;
      title.get_style_context ().add_class ("card-title");
      title.clicked.connect (() => opened ());
      // Nothing to open without favorites yet
      title.sensitive = !tiles.is_empty;

      var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
      box.halign = Gtk.Align.CENTER;
      box.valign = Gtk.Align.START;
      box.add (grid);
      box.add (title);
      add (box);
    }

    public static Gtk.Image create_image (GLib.DesktopAppInfo info, int size) {
      var icon = info.get_icon ();
      // GTK shows a broken image for an icon that is missing
      unowned GLib.FileIcon? file_icon = (icon as GLib.FileIcon);
      var found = (file_icon != null ? file_icon.file.query_exists ()
                                     : icon != null && Gtk.IconTheme.get_default ().lookup_by_gicon (icon, size, 0) != null);

      var image = new Gtk.Image.from_gicon (found ? icon : new GLib.ThemedIcon ("application-x-executable"),
                                            Gtk.IconSize.DIALOG);
      image.pixel_size = size;

      return image;
    }
  }
}
