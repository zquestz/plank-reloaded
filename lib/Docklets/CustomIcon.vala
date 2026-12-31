//
// Copyright (C) 2026 Plank Reloaded Developers
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

/**
 * Lets the user choose an icon of their own for a docklet.
 */
namespace Plank.CustomIcon {
  /**
   * Shows a dialog to choose an image file, and waits for it to close. The
   * docklet can be taken off its dock meanwhile, so check that its Container
   * isn't null before saving the choice: that would bring back the settings
   * file deleted with it.
   *
   * @return the URI of the chosen file, or null if none was chosen
   */
  public static string? choose () {
    var file_chooser = new Gtk.FileChooserDialog (_("Choose Custom Icon"), null, Gtk.FileChooserAction.OPEN,
                                                  _("_Cancel"), Gtk.ResponseType.CANCEL,
                                                  _("_Select"), Gtk.ResponseType.ACCEPT);

    string[] icon_paths = {
      "/usr/share/icons",
      "/usr/share/pixmaps",
      GLib.Environment.get_home_dir () + "/.local/share/icons"
    };

    foreach (unowned string path in icon_paths) {
      if (GLib.File.new_for_path (path).query_exists ()) {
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
        preview.set_from_pixbuf (new Gdk.Pixbuf.from_file_at_scale (filename, 128, 128, true));
        file_chooser.set_preview_widget_active (true);
      } catch (Error e) {
        file_chooser.set_preview_widget_active (false);
      }
    });

    string? uri = null;
    if (file_chooser.run () == Gtk.ResponseType.ACCEPT)
      uri = file_chooser.get_uri ();

    file_chooser.destroy ();

    return uri;
  }
}
