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
  /**
   * What the launchpad's contents are on: the desktop, blurred, under a dark
   * layer. It is a still picture, taken as the launchpad opens, so it works
   * without a window manager that blurs, and costs nothing once made.
   */
  class LaunchpadBackground : GLib.Object {
    // The desktop is blurred this many times smaller, which is most of the
    // blur by itself and leaves few pixels to work on
    const int BLUR_SHRINK = 8;
    const int BLUR_RADIUS = 5;
    // The edge pixels are repeated this far around the picture, or the blur
    // would take in the emptiness past them and darken the edges
    const int BLUR_MARGIN = 3 * BLUR_RADIUS;

    // The blurred desktop, small, and how much larger it is drawn
    Surface? blurred = null;
    double blurred_scale_x = 1.0;
    double blurred_scale_y = 1.0;
    // The blurred desktop at full size with the dark layer over it, drawn
    // once, as the window is drawn again at every hover
    Cairo.Surface? background = null;
    int shown_transparency = 25;

    /**
     * How much of the desktop shows through the dark layer, in percent.
     */
    public int transparency {
      get { return shown_transparency; }
      set {
        shown_transparency = value;
        paint ();
      }
    }

    /**
     * Blurs what a monitor shows now.
     *
     * @param screen the monitor's screen
     * @param geometry the monitor's area
     */
    public void take (Gdk.Screen screen, Gdk.Rectangle geometry) {
      clear ();

      var width = int.max (1, geometry.width / BLUR_SHRINK), height = int.max (1, geometry.height / BLUR_SHRINK);

      // Made smaller by the X server, which then sends a 64th of the
      // monitor's pixels rather than all of them. The fast scaling is enough
      // for a picture that is blurred next
      var root = screen.get_root_window ();
      var shrunk = root.create_similar_surface (Cairo.Content.COLOR, width, height);
      var shrunk_cr = new Cairo.Context (shrunk);
      shrunk_cr.scale ((double) width / geometry.width, (double) height / geometry.height);
      Gdk.cairo_set_source_window (shrunk_cr, root, -geometry.x, -geometry.y);
      shrunk_cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
      shrunk_cr.paint ();

      var small = new Surface (width + 2 * BLUR_MARGIN, height + 2 * BLUR_MARGIN);
      unowned Cairo.Context small_cr = small.Context;
      small_cr.set_source_surface (shrunk, BLUR_MARGIN, BLUR_MARGIN);
      small_cr.get_source ().set_extend (Cairo.Extend.PAD);
      small_cr.paint ();
      small.gaussian_blur (BLUR_RADIUS);

      blurred = small;
      blurred_scale_x = (double) geometry.width / width;
      blurred_scale_y = (double) geometry.height / height;
      background = root.create_similar_surface (Cairo.Content.COLOR, geometry.width, geometry.height);
      paint ();
    }

    /**
     * Frees the picture, which isn't needed while the launchpad is closed.
     */
    public void clear () {
      blurred = null;
      background = null;
    }

    /**
     * Draws the picture, or without one the dark layer alone.
     *
     * @param cr the context to draw to
     * @param composited whether the desktop can show through the window
     */
    public void draw (Cairo.Context cr, bool composited) {
      // One paint: the picture has the dark layer in it already
      cr.save ();
      cr.set_operator (Cairo.Operator.SOURCE);
      if (background != null)
        cr.set_source_surface (background, 0, 0);
      else
        set_shade (cr, composited ? 1.0 - shown_transparency / 100.0 : 1.0);
      cr.paint ();
      cr.restore ();
    }

    void paint () {
      if (blurred == null || background == null)
        return;

      var cr = new Cairo.Context (background);
      cr.set_operator (Cairo.Operator.SOURCE);
      cr.save ();
      cr.scale (blurred_scale_x, blurred_scale_y);
      cr.set_source_surface (blurred.Internal, -BLUR_MARGIN, -BLUR_MARGIN);
      cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
      cr.paint ();
      cr.restore ();

      cr.set_operator (Cairo.Operator.OVER);
      set_shade (cr, 1.0 - shown_transparency / 100.0);
      cr.paint ();
    }

    static void set_shade (Cairo.Context cr, double alpha) {
      cr.set_source_rgba (0.07, 0.07, 0.10, alpha);
    }
  }
}
