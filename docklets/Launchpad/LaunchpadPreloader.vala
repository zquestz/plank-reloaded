//
// Copyright (C) 2027 Plank Reloaded Developers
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
   * Makes the launchpad's applications ready before they are first drawn. GTK
   * would load their icons and lay out their names only then, which would
   * make the window manager's opening animation stutter, and the first letters
   * of a search slow to show.
   */
  class LaunchpadPreloader : GLib.Object {
    // The widgets made ready at a time, so the dock stays responsive
    const int STEP = 4;

    // GTK's images find an icon loaded already as long as it is held
    Gee.ArrayList<Gtk.IconInfo> icons = new Gee.ArrayList<Gtk.IconInfo> ();
    Gee.ArrayList<Gtk.Widget> widgets = new Gee.ArrayList<Gtk.Widget> ();
    int next = 0;
    uint idle_id = 0U;

    /**
     * Makes what containers hold ready in the background, bit by bit.
     *
     * @param containers the containers, in the order they will be needed
     */
    public void prepare (Gtk.Container[] containers) {
      clear ();
      foreach (unowned Gtk.Container container in containers)
        foreach (unowned Gtk.Widget child in container.get_children ())
          widgets.add (child);
      idle_id = GLib.Idle.add (prepare_some);
    }

    /**
     * Stops, and lets go of the icons.
     */
    public void clear () {
      if (idle_id > 0U) {
        GLib.Source.remove (idle_id);
        idle_id = 0U;
      }
      widgets.clear ();
      next = 0;
      icons.clear ();
    }

    bool prepare_some () {
      for (var i = 0; i < STEP && next < widgets.size; i++) {
        var widget = widgets[next++];
        load_icons (widget);
        // GTK keeps the sizes, which take laying out the text
        int width, height;
        widget.get_preferred_width (null, out width);
        widget.get_preferred_height_for_width (width, null, out height);
      }

      if (next < widgets.size)
        return GLib.Source.CONTINUE;

      widgets.clear ();
      idle_id = 0U;
      return GLib.Source.REMOVE;
    }

    void load_icons (Gtk.Widget widget) {
      unowned Gtk.Image? image = (widget as Gtk.Image);
      if (image != null)
        load_icon (image);
      else if (widget is Gtk.Container)
        ((Gtk.Container) widget).foreach (load_icons);
    }

    // Looked up just as the image will, or it wouldn't find this one
    void load_icon (Gtk.Image image) {
      var icon = (image.gicon as GLib.ThemedIcon);
      if (icon == null || image.pixel_size < 1)
        return;

      var info = Gtk.IconTheme.get_default ().lookup_by_gicon_for_scale (
        icon, image.pixel_size, image.get_scale_factor (),
        Gtk.IconLookupFlags.USE_BUILTIN | Gtk.IconLookupFlags.FORCE_SIZE
        | (image.get_direction () == Gtk.TextDirection.RTL ? Gtk.IconLookupFlags.DIR_RTL
                                                           : Gtk.IconLookupFlags.DIR_LTR));
      if (info == null)
        return;

      icons.add (info);
      // Read in a thread of GTK's. Finishing is what gives the icon its picture
      info.load_icon_async.begin (null, (object, result) => {
        try {
          ((Gtk.IconInfo) object).load_icon_async.end (result);
        } catch (Error e) {
          debug ("Launchpad: could not load an icon: %s", e.message);
        }
      });
    }
  }
}
