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

using Plank;

namespace Docky {
  public class LaunchpadDockItem : DockletItem {
    public LaunchpadDockItem.with_dockitem_file (GLib.File file) {
      GLib.Object (Prefs: new LaunchpadPreferences.with_file (file));
    }

    construct {
      Icon = LaunchpadDocklet.ICON;
      Text = _("Launchpad");

      LaunchpadService.start ();
      // Switched in the launchpad too, and kept here
      Prefs.bind_property ("GroupByCategory", LaunchpadService.get_window (), "grouped",
                           GLib.BindingFlags.BIDIRECTIONAL | GLib.BindingFlags.SYNC_CREATE);
      Prefs.bind_property ("Transparency", LaunchpadService.get_window (), "transparency",
                           GLib.BindingFlags.BIDIRECTIONAL | GLib.BindingFlags.SYNC_CREATE);
    }

    protected override AnimationType on_clicked (PopupButton button, Gdk.ModifierType mod, uint32 event_time) {
      if (button != PopupButton.LEFT)
        return AnimationType.NONE;

      LaunchpadService.get_window ().toggle (event_time);
      return AnimationType.DARKEN;
    }

    public override Gee.ArrayList<Gtk.MenuItem> get_menu_items () {
      unowned LaunchpadPreferences prefs = (LaunchpadPreferences) Prefs;
      var items = new Gee.ArrayList<Gtk.MenuItem> ();

      var groups_item = new Gtk.CheckMenuItem.with_label (_("Group by Category"));
      groups_item.active = prefs.GroupByCategory;
      groups_item.activate.connect (() => prefs.GroupByCategory = !prefs.GroupByCategory);
      items.add (groups_item);

      return items;
    }
  }
}
