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

namespace Docky {
  /**
   * Selects an area from a frozen screenshot. Click to select a monitor,
   * press Enter to select the entire screen, or press Escape to cancel.
   */
  public class ClippyScreenshotSelector : Gtk.Window {
    // A click stays below this threshold on both axes, in logical pixels.
    private const int MIN_DRAG = 4;
    private const int GRAB_ATTEMPTS = 20;
    private const uint GRAB_RETRY_DELAY = 25;

    /**
     * @param image the chosen area, in device pixels
     * @param area the same area in logical screen coordinates
     */
    public signal void selected (Gdk.Pixbuf image, Gdk.Rectangle area);
    public signal void cancelled ();

    private Gdk.Pixbuf shot;
    private int scale;
    private Cairo.Surface? surface = null;
    private int screen_width;
    private int screen_height;

    private bool dragging = false;
    private double start_x;
    private double start_y;
    private double end_x;
    private double end_y;

    private bool grabbed = false;
    private bool finished = false;
    private int grab_attempts = 0;
    private uint grab_retry_id = 0U;

    /**
     * @param shot the whole screen, in device pixels
     * @param scale the screen's scale factor
     */
    public ClippyScreenshotSelector (Gdk.Pixbuf shot, int scale) {
      GLib.Object (type: Gtk.WindowType.POPUP);
      this.shot = shot;
      this.scale = int.max (scale, 1);

      unowned Gdk.Window root = get_screen ().get_root_window ();
      screen_width = root.get_width ();
      screen_height = root.get_height ();

      app_paintable = true;
      move (0, 0);
      set_default_size (screen_width, screen_height);
      set_size_request (screen_width, screen_height);

      add_events (Gdk.EventMask.BUTTON_PRESS_MASK
                  | Gdk.EventMask.BUTTON_RELEASE_MASK
                  | Gdk.EventMask.POINTER_MOTION_MASK
                  | Gdk.EventMask.KEY_PRESS_MASK);

      draw.connect (on_draw);
      button_press_event.connect (on_button_press);
      button_release_event.connect (on_button_release);
      motion_notify_event.connect (on_motion);
      key_press_event.connect (on_key_press);
      map_event.connect (() => {
        try_grab ();
        return false;
      });
      destroy.connect (() => {
        if (grab_retry_id > 0U) {
          GLib.Source.remove (grab_retry_id);
          grab_retry_id = 0U;
        }
        ungrab ();
      });
    }

    public void start () {
      show_all ();
    }

    // The menu or click that started capture may still hold the grab.
    private void try_grab () {
      if (finished) {
        return;
      }

      unowned Gdk.Window? window = get_window ();
      if (window == null) {
        return;
      }

      var cursor = new Gdk.Cursor.for_display (get_display (), Gdk.CursorType.CROSSHAIR);
      var status = get_display ().get_default_seat ().grab (window, Gdk.SeatCapabilities.ALL,
                                                            false, cursor, null, null);
      if (status == Gdk.GrabStatus.SUCCESS) {
        grabbed = true;
        return;
      }

      if (++grab_attempts >= GRAB_ATTEMPTS) {
        warning ("Clippy: could not grab the pointer and keyboard");
        cancel ();
        return;
      }

      grab_retry_id = GLib.Timeout.add (GRAB_RETRY_DELAY, () => {
        grab_retry_id = 0U;
        try_grab ();
        return GLib.Source.REMOVE;
      });
    }

    private void ungrab () {
      if (grabbed) {
        get_display ().get_default_seat ().ungrab ();
        grabbed = false;
      }
    }

    private Gdk.Rectangle selection () {
      int x0 = (int) Math.floor (double.min (start_x, end_x));
      int y0 = (int) Math.floor (double.min (start_y, end_y));
      int x1 = (int) Math.ceil (double.max (start_x, end_x));
      int y1 = (int) Math.ceil (double.max (start_y, end_y));

      x0 = x0.clamp (0, screen_width);
      y0 = y0.clamp (0, screen_height);
      x1 = x1.clamp (0, screen_width);
      y1 = y1.clamp (0, screen_height);

      return { x0, y0, x1 - x0, y1 - y0 };
    }

    private bool on_draw (Cairo.Context cr) {
      if (surface == null) {
        surface = Gdk.cairo_surface_create_from_pixbuf (shot, scale, get_window ());
      }

      cr.set_operator (Cairo.Operator.SOURCE);
      cr.set_source_surface (surface, 0, 0);
      cr.paint ();
      cr.set_operator (Cairo.Operator.OVER);

      // Dim everything outside the selection
      cr.set_source_rgba (0, 0, 0, 0.45);
      cr.rectangle (0, 0, screen_width, screen_height);
      if (dragging) {
        var r = selection ();
        cr.rectangle (r.x, r.y, r.width, r.height);
        cr.set_fill_rule (Cairo.FillRule.EVEN_ODD);
      }
      cr.fill ();

      if (dragging) {
        var r = selection ();
        cr.set_line_width (1);
        cr.set_source_rgba (1, 1, 1, 0.9);
        cr.rectangle (r.x + 0.5, r.y + 0.5, int.max (r.width - 1, 0), int.max (r.height - 1, 0));
        cr.stroke ();
        draw_size_label (cr, r);
      }

      return true;
    }

    private void draw_size_label (Cairo.Context cr, Gdk.Rectangle r) {
      var text = "%d × %d".printf (r.width * scale, r.height * scale);
      var layout = create_pango_layout (text);
      int text_width, text_height;
      layout.get_pixel_size (out text_width, out text_height);

      int pad = 4;
      double x = r.x;
      double y = r.y - text_height - 2 * pad - 4;
      if (y < 0) {
        y = r.y + 4;
        x = r.x + 4;
      }
      x = x.clamp (0, double.max (0, screen_width - text_width - 2 * pad));

      cr.set_source_rgba (0, 0, 0, 0.7);
      cr.rectangle (x, y, text_width + 2 * pad, text_height + 2 * pad);
      cr.fill ();
      cr.set_source_rgb (1, 1, 1);
      cr.move_to (x + pad, y + pad);
      Pango.cairo_show_layout (cr, layout);
    }

    private bool on_button_press (Gdk.EventButton event) {
      if (event.button == Gdk.BUTTON_SECONDARY) {
        cancel ();
        return true;
      }
      if (event.button != Gdk.BUTTON_PRIMARY) {
        return true;
      }

      dragging = true;
      start_x = end_x = event.x;
      start_y = end_y = event.y;
      queue_draw ();
      return true;
    }

    private bool on_motion (Gdk.EventMotion event) {
      if (dragging) {
        end_x = event.x;
        end_y = event.y;
        queue_draw ();
      }
      return true;
    }

    private bool on_button_release (Gdk.EventButton event) {
      if (event.button != Gdk.BUTTON_PRIMARY || !dragging) {
        return true;
      }

      end_x = event.x;
      end_y = event.y;
      dragging = false;

      var r = selection ();
      if (r.width < MIN_DRAG && r.height < MIN_DRAG) {
        var monitor = get_display ().get_monitor_at_point ((int) event.x, (int) event.y);
        r = monitor.get_geometry ();
      } else {
        r.width = int.max (r.width, 1);
        r.height = int.max (r.height, 1);
      }

      finish (r);
      return true;
    }

    private bool on_key_press (Gdk.EventKey event) {
      switch (event.keyval) {
      case Gdk.Key.Escape:
        cancel ();
        return true;
      case Gdk.Key.Return:
      case Gdk.Key.KP_Enter:
        finish ({ 0, 0, screen_width, screen_height });
        return true;
      }
      return true;
    }

    private void finish (Gdk.Rectangle r) {
      if (finished) {
        return;
      }
      finished = true;
      ungrab ();
      hide ();

      int x = (r.x * scale).clamp (0, shot.width - 1);
      int y = (r.y * scale).clamp (0, shot.height - 1);
      int width = int.min (r.width * scale, shot.width - x);
      int height = int.min (r.height * scale, shot.height - y);

      // A copy, so the whole screen's pixels can be freed
      var image = new Gdk.Pixbuf.subpixbuf (shot, x, y, width, height).copy ();
      selected (image, r);
      destroy ();
    }

    private void cancel () {
      if (finished) {
        return;
      }
      finished = true;
      ungrab ();
      cancelled ();
      destroy ();
    }
  }
}
