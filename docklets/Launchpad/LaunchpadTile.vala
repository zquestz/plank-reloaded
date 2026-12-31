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
   * One application in the launchpad grid.
   */
  class LaunchpadTile : Gtk.FlowBoxChild {
    public GLib.DesktopAppInfo info { get; construct; }
    // The menu folder the application is in, as the launchpad's groups count
    public int group { get; private set; }
    // How well it matches the search, worked out once for each change of it
    // rather than at every comparison of the sort; -1 when it doesn't
    public int search_rank = -1;
    // The name as the sort compares it, worked out once
    public string sort_key;

    // The name as shown, and all the text a search looks through
    string name_key;
    string search_key;

    public LaunchpadTile (GLib.DesktopAppInfo info, int group, int icon_size) {
      GLib.Object (info: info);

      this.group = group;
      sort_key = info.get_display_name ().collate_key ();
      name_key = info.get_display_name ().down ();

      // The untranslated name too, so "files" finds the file manager in any
      // language, and the command, which is often what one remembers
      var parts = new GLib.StringBuilder (name_key);
      string?[] others = { info.get_string ("Name"), info.get_generic_name (), info.get_executable () };
      foreach (unowned string? other in others)
        if (other != null)
          parts.append ("\n").append (GLib.Path.get_basename (other).down ());
      foreach (unowned string keyword in info.get_keywords ())
        parts.append ("\n").append (keyword.down ());
      search_key = parts.str;

      var label = new Gtk.Label (info.get_display_name ());
      label.ellipsize = Pango.EllipsizeMode.END;
      label.max_width_chars = 14;
      label.width_chars = 14;
      label.justify = Gtk.Justification.CENTER;

      var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
      box.margin = 10;
      box.pack_start (LaunchpadCard.create_image (info, icon_size), false, false, 0);
      box.pack_start (label, false, false, 0);
      add (box);
      tooltip_text = info.get_description ();
    }

    /**
     * How well the application matches a search, the lower the better.
     *
     * @param searches the search as typed and in the other keyboard layouts
     * @return the rank, or -1 when it doesn't match
     */
    public int rank (Gee.List<string> searches) {
      var best = -1;
      foreach (var search in searches) {
        var all = true;
        foreach (unowned string word in search.split (" "))
          all = all && search_key.contains (word);
        if (!all)
          continue;

        int rank;
        if (name_key.has_prefix (search))
          rank = 0;
        else if (name_key.contains (" " + search))
          rank = 1;
        else if (name_key.contains (search))
          rank = 2;
        else
          rank = 3;
        best = (best < 0 ? rank : int.min (best, rank));
      }

      return best;
    }
  }
}
