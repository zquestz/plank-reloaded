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
    // Set while the item is on a dock and counted by the service
    bool registered = false;

    public LaunchpadDockItem.with_dockitem_file (GLib.File file) {
      GLib.Object (Prefs: new LaunchpadPreferences.with_file (file));
    }

    /**
     * This item's own settings, which its dock keeps.
     */
    public unowned LaunchpadPreferences prefs {
      get { return (LaunchpadPreferences) Prefs; }
    }

    construct {
      update_icon ();
      Text = _("Launchpad");

      notify["Container"].connect (container_changed);
      Prefs.notify["GroupByCategory"].connect (prefs_changed);
      Prefs.notify["Transparency"].connect (prefs_changed);
      Prefs.notify["CustomIcon"].connect (update_icon);
    }

    void update_icon () {
      Icon = (has_custom_icon () ? prefs.CustomIcon : LaunchpadDocklet.ICON);
    }

    bool has_custom_icon () {
      return (prefs.CustomIcon != null && prefs.CustomIcon != "");
    }

    ~LaunchpadDockItem () {
      if (registered)
        LaunchpadService.unregister (this);
    }

    // An item that is built and dropped, as a duplicate is, starts nothing
    void container_changed () {
      if (Container != null && !registered) {
        registered = true;
        LaunchpadService.register (this);
      } else if (Container == null && registered) {
        registered = false;
        LaunchpadService.unregister (this);
      }
    }

    void prefs_changed () {
      LaunchpadService.settings_changed (this);
    }

    protected override AnimationType on_clicked (PopupButton button, Gdk.ModifierType mod, uint32 event_time) {
      if (button != PopupButton.LEFT)
        return AnimationType.NONE;

      LaunchpadService.toggle_for (this, event_time);
      return AnimationType.DARKEN;
    }

    public override Gee.ArrayList<Gtk.MenuItem> get_menu_items () {
      var items = new Gee.ArrayList<Gtk.MenuItem> ();

      var custom_icon_item = create_menu_item (_("Choose Custom Icon..."), "document-properties", false);
      custom_icon_item.activate.connect (show_icon_picker);
      items.add (custom_icon_item);

      if (has_custom_icon ()) {
        var reset_icon_item = create_menu_item (_("Reset to Default Icon"), "edit-clear", false);
        reset_icon_item.activate.connect (() => prefs.CustomIcon = "");
        items.add (reset_icon_item);
      }

      items.add (new Gtk.SeparatorMenuItem ());

      var groups_item = new Gtk.CheckMenuItem.with_label (_("Group by Category"));
      groups_item.active = prefs.GroupByCategory;
      groups_item.activate.connect (() => prefs.GroupByCategory = !prefs.GroupByCategory);
      items.add (groups_item);

      return items;
    }

    void show_icon_picker () {
      var file_chooser = new Gtk.FileChooserDialog (
                                                    _("Choose Custom Icon"),
                                                    null,
                                                    Gtk.FileChooserAction.OPEN,
                                                    _("_Cancel"), Gtk.ResponseType.CANCEL,
                                                    _("_Select"), Gtk.ResponseType.ACCEPT
      );

      string[] icon_paths = {
        "/usr/share/icons",
        "/usr/share/pixmaps",
        GLib.Environment.get_home_dir () + "/.local/share/icons"
      };

      foreach (var path in icon_paths) {
        var dir = File.new_for_path (path);
        if (dir.query_exists ()) {
          file_chooser.set_current_folder (path);
          break;
        }
      }

      var filter = new Gtk.FileFilter ();
      filter.set_name (_("Image Files"));
      filter.add_mime_type ("image/png");
      filter.add_mime_type ("image/jpeg");
      filter.add_mime_type ("image/svg+xml");
      filter.add_mime_type ("image/webp");
      filter.add_pattern ("*.png");
      filter.add_pattern ("*.jpg");
      filter.add_pattern ("*.jpeg");
      filter.add_pattern ("*.svg");
      filter.add_pattern ("*.xpm");
      filter.add_pattern ("*.webp");
      file_chooser.add_filter (filter);

      var preview = new Gtk.Image ();
      preview.set_size_request (128, 128);
      file_chooser.set_preview_widget (preview);
      file_chooser.set_use_preview_label (false);

      file_chooser.update_preview.connect (() => {
        string? filename = file_chooser.get_preview_filename ();
        if (filename == null) {
          file_chooser.set_preview_widget_active (false);
          return;
        }

        try {
          var pixbuf = new Gdk.Pixbuf.from_file_at_scale (filename, 128, 128, true);
          preview.set_from_pixbuf (pixbuf);
          file_chooser.set_preview_widget_active (true);
        } catch (Error e) {
          file_chooser.set_preview_widget_active (false);
        }
      });

      if (file_chooser.run () == Gtk.ResponseType.ACCEPT)
        prefs.CustomIcon = file_chooser.get_uri ();

      file_chooser.destroy ();
    }
  }
}
