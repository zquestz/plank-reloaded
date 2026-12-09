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
  // Stroke coordinates and width are in image pixels.
  public class ClippyScreenshotStroke : GLib.Object {
    public Gdk.RGBA color;
    public double width;
    // x and y of each point in turn
    private double[] coords = {};

    public ClippyScreenshotStroke (Gdk.RGBA color, double width) {
      this.color = color;
      this.width = width;
    }

    public void add_point (double x, double y) {
      coords += x;
      coords += y;
    }

    public void draw (Cairo.Context cr) {
      if (coords.length == 0) {
        return;
      }

      cr.set_source_rgba (color.red, color.green, color.blue, color.alpha);
      cr.set_line_width (width);
      cr.set_line_cap (Cairo.LineCap.ROUND);
      cr.set_line_join (Cairo.LineJoin.ROUND);

      cr.move_to (coords[0], coords[1]);
      if (coords.length == 2) {
        cr.line_to (coords[0], coords[1]);
      }
      for (int i = 2; i < coords.length; i += 2) {
        cr.line_to (coords[i], coords[i + 1]);
      }
      cr.stroke ();
    }
  }

  public class ClippyScreenshotEditor : Gtk.Window {
    private const string[] COLORS = { "#e01b24", "#f6d32d", "#33d17a", "#3584e4", "#000000", "#ffffff" };
    // Pencil widths in logical pixels.
    private const int[] WIDTHS = { 2, 4, 8 };
    private const double MAX_SCREEN_FRACTION = 0.8;

    // Leave room to start strokes at the image edge.
    private const int PADDING = 24;

    public signal void copied (Gdk.Pixbuf image);

    private Gdk.Pixbuf image;
    private int scale;
    private Gtk.HeaderBar header;
    private Gtk.DrawingArea canvas;
    private Gtk.Button undo_button;

    private Gee.ArrayList<ClippyScreenshotStroke> strokes = new Gee.ArrayList<ClippyScreenshotStroke> ();
    private ClippyScreenshotStroke? current = null;
    private Gdk.RGBA color;
    private int width_index = 1;

    private double view_scale = 1.0;
    private double offset_x = 0.0;
    private double offset_y = 0.0;

    /**
     * @param image the source image, in device pixels
     * @param scale the screen's scale factor
     */
    public ClippyScreenshotEditor (Gdk.Pixbuf image, int scale) {
      GLib.Object (type: Gtk.WindowType.TOPLEVEL);
      this.image = image;
      this.scale = int.max (scale, 1);
      color.parse (COLORS[0]);

      title = _("Screenshot");
      role = "screenshot-editor";

      build_ui ();
      update_undo ();

      key_press_event.connect (on_key_press);
    }

    private void build_ui () {
      header = new Gtk.HeaderBar ();
      header.show_close_button = true;
      header.title = _("Screenshot");
      header.subtitle = "%d × %d".printf (image.width, image.height);
      set_titlebar (header);

      undo_button = new Gtk.Button.from_icon_name ("edit-undo-symbolic", Gtk.IconSize.BUTTON);
      undo_button.tooltip_text = _("Undo (Ctrl+Z)");
      undo_button.clicked.connect (undo);
      header.pack_start (undo_button);

      var colors = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
      colors.get_style_context ().add_class (Gtk.STYLE_CLASS_LINKED);
      Gtk.RadioButton? group = null;
      foreach (unowned string spec in COLORS) {
        var rgba = Gdk.RGBA ();
        rgba.parse (spec);
        var button = new Gtk.RadioButton.from_widget (group);
        group = button;
        button.set_mode (false);
        button.add (make_swatch (rgba, 0));
        button.toggled.connect (() => {
          if (button.active) {
            color = rgba;
          }
        });
        colors.pack_start (button, false, false, 0);
      }
      header.pack_start (colors);

      var widths = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
      widths.get_style_context ().add_class (Gtk.STYLE_CLASS_LINKED);
      group = null;
      for (int i = 0; i < WIDTHS.length; i++) {
        int index = i;
        var button = new Gtk.RadioButton.from_widget (group);
        group = button;
        button.set_mode (false);
        button.add (make_swatch (null, WIDTHS[i]));
        button.tooltip_text = _("Pencil Width %d").printf (WIDTHS[i]);
        button.active = (i == width_index);
        button.toggled.connect (() => {
          if (button.active) {
            width_index = index;
          }
        });
        widths.pack_start (button, false, false, 0);
      }
      header.pack_start (widths);

      var copy_button = new Gtk.Button.with_label (_("Copy"));
      copy_button.tooltip_text = _("Copy to Clipboard and Close (Ctrl+C)");
      copy_button.get_style_context ().add_class (Gtk.STYLE_CLASS_SUGGESTED_ACTION);
      copy_button.clicked.connect (copy_and_close);
      header.pack_end (copy_button);

      var save_button = new Gtk.Button.from_icon_name ("document-save-symbolic", Gtk.IconSize.BUTTON);
      save_button.tooltip_text = _("Save as PNG (Ctrl+S)");
      save_button.clicked.connect (save);
      header.pack_end (save_button);

      canvas = new Gtk.DrawingArea ();
      canvas.add_events (Gdk.EventMask.BUTTON_PRESS_MASK
                         | Gdk.EventMask.BUTTON_RELEASE_MASK
                         | Gdk.EventMask.BUTTON_MOTION_MASK);
      canvas.draw.connect (on_draw);
      canvas.button_press_event.connect (on_button_press);
      canvas.motion_notify_event.connect (on_motion);
      canvas.button_release_event.connect (on_button_release);
      canvas.realize.connect (() => {
        canvas.get_window ().set_cursor (
          new Gdk.Cursor.for_display (get_display (), Gdk.CursorType.PENCIL));
      });
      add (canvas);
    }

    private Gtk.Widget make_swatch (Gdk.RGBA? fill, int width) {
      var area = new Gtk.DrawingArea ();
      area.set_size_request (16, 16);
      area.draw.connect ((cr) => {
        double w = area.get_allocated_width ();
        double h = area.get_allocated_height ();
        if (fill != null) {
          cr.set_source_rgba (fill.red, fill.green, fill.blue, 1);
          cr.arc (w / 2, h / 2, 6, 0, 2 * Math.PI);
          cr.fill_preserve ();
          cr.set_source_rgba (0.5, 0.5, 0.5, 0.8);
          cr.set_line_width (1);
          cr.stroke ();
        } else {
          var fg = area.get_style_context ().get_color (area.get_state_flags ());
          cr.set_source_rgba (fg.red, fg.green, fg.blue, fg.alpha);
          cr.arc (w / 2, h / 2, width / 2.0 + 0.5, 0, 2 * Math.PI);
          cr.fill ();
        }
        return false;
      });
      return area;
    }

    /**
     * Shows the window centered on the monitor that holds the middle of area,
     * at the image's size or smaller if it would not fit.
     */
    public void present_at (Gdk.Rectangle area) {
      var monitor = get_display ().get_monitor_at_point (area.x + area.width / 2,
                                                         area.y + area.height / 2);
      var workarea = monitor.get_workarea ();

      double logical_width = (double) image.width / scale;
      double logical_height = (double) image.height / scale;
      double fit = double.min (1.0, double.min (
        (workarea.width * MAX_SCREEN_FRACTION - 2 * PADDING) / logical_width,
        (workarea.height * MAX_SCREEN_FRACTION - 2 * PADDING) / logical_height));

      int header_height;
      header.get_preferred_height (null, out header_height);

      int width = int.max ((int) (logical_width * fit) + 2 * PADDING, 320);
      int height = int.max ((int) (logical_height * fit) + 2 * PADDING, 120);
      canvas.set_size_request (320, 120);
      set_default_size (width, height + header_height);

      show_all ();

      int window_width, window_height;
      get_size (out window_width, out window_height);
      move (workarea.x + (workarea.width - window_width) / 2,
            workarea.y + (workarea.height - window_height) / 2);
      present ();
    }

    private bool on_draw (Cairo.Context cr) {
      double alloc_width = canvas.get_allocated_width ();
      double alloc_height = canvas.get_allocated_height ();

      double room_width = double.max (alloc_width - 2 * PADDING, 1);
      double room_height = double.max (alloc_height - 2 * PADDING, 1);
      // Never larger than one image pixel per device pixel
      view_scale = double.min (1.0 / scale, double.min (room_width / image.width,
                                                        room_height / image.height));
      offset_x = Math.floor ((alloc_width - image.width * view_scale) / 2);
      offset_y = Math.floor ((alloc_height - image.height * view_scale) / 2);

      cr.set_source_rgb (0.2, 0.2, 0.2);
      cr.paint ();

      cr.set_source_rgba (1, 1, 1, 0.15);
      cr.set_line_width (1);
      cr.rectangle (offset_x - 0.5, offset_y - 0.5,
                    Math.ceil (image.width * view_scale) + 1,
                    Math.ceil (image.height * view_scale) + 1);
      cr.stroke ();

      cr.save ();
      cr.translate (offset_x, offset_y);
      cr.scale (view_scale, view_scale);
      cr.rectangle (0, 0, image.width, image.height);
      cr.clip ();
      Gdk.cairo_set_source_pixbuf (cr, image, 0, 0);
      cr.get_source ().set_filter (Cairo.Filter.GOOD);
      cr.paint ();
      foreach (var stroke in strokes) {
        stroke.draw (cr);
      }
      cr.restore ();

      return true;
    }

    private void to_image (double x, double y, out double image_x, out double image_y) {
      image_x = ((x - offset_x) / view_scale).clamp (0, image.width);
      image_y = ((y - offset_y) / view_scale).clamp (0, image.height);
    }

    private bool on_button_press (Gdk.EventButton event) {
      if (event.button != Gdk.BUTTON_PRIMARY || event.type != Gdk.EventType.BUTTON_PRESS) {
        return false;
      }

      double x, y;
      to_image (event.x, event.y, out x, out y);
      current = new ClippyScreenshotStroke (color, WIDTHS[width_index] * scale);
      current.add_point (x, y);
      strokes.add (current);
      update_undo ();
      canvas.queue_draw ();
      return true;
    }

    private bool on_motion (Gdk.EventMotion event) {
      if (current == null) {
        return false;
      }

      double x, y;
      to_image (event.x, event.y, out x, out y);
      current.add_point (x, y);
      canvas.queue_draw ();
      return true;
    }

    private bool on_button_release (Gdk.EventButton event) {
      if (event.button == Gdk.BUTTON_PRIMARY) {
        current = null;
      }
      return false;
    }

    private void undo () {
      if (strokes.size == 0) {
        return;
      }
      current = null;
      strokes.remove_at (strokes.size - 1);
      update_undo ();
      canvas.queue_draw ();
    }

    private void update_undo () {
      undo_button.sensitive = strokes.size > 0;
    }

    private bool on_key_press (Gdk.EventKey event) {
      var mods = event.state & Gtk.accelerator_get_default_mod_mask ();
      bool ctrl = mods == Gdk.ModifierType.CONTROL_MASK;

      if (ctrl && is_key (event, Gdk.Key.z)) {
        undo ();
        return true;
      }
      if (ctrl && is_key (event, Gdk.Key.c)) {
        copy_and_close ();
        return true;
      }
      if (ctrl && is_key (event, Gdk.Key.s)) {
        save ();
        return true;
      }
      if (mods == 0 && event.keyval == Gdk.Key.Escape) {
        destroy ();
        return true;
      }
      return false;
    }

    /**
     * Matches Latin shortcuts by keyval, with a keycode fallback for
     * non-Latin layouts.
     */
    private bool is_key (Gdk.EventKey event, uint keyval) {
      uint typed = Gdk.keyval_to_lower (event.keyval);
      if (typed == keyval) {
        return true;
      }
      if (typed >= Gdk.Key.a && typed <= Gdk.Key.z) {
        return false;
      }

      Gdk.KeymapKey[] keys;
      if (Gdk.Keymap.get_for_display (get_display ()).get_entries_for_keyval (keyval, out keys)) {
        foreach (var key in keys) {
          if (key.keycode == event.hardware_keycode) {
            return true;
          }
        }
      }
      return false;
    }

    private Gdk.Pixbuf render () {
      var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, image.width, image.height);
      var cr = new Cairo.Context (surface);
      Gdk.cairo_set_source_pixbuf (cr, image, 0, 0);
      cr.paint ();
      foreach (var stroke in strokes) {
        stroke.draw (cr);
      }
      return Gdk.pixbuf_get_from_surface (surface, 0, 0, image.width, image.height);
    }

    private void copy_and_close () {
      var result = render ();
      var clipboard = Gtk.Clipboard.get_for_display (get_display (), Gdk.SELECTION_CLIPBOARD);
      clipboard.set_image (result);
      // Let the clipboard manager retain the image after Plank exits.
      clipboard.store ();
      copied (result);
      destroy ();
    }

    private void save () {
      var dialog = new Gtk.FileChooserNative (_("Save Screenshot"), this,
                                              Gtk.FileChooserAction.SAVE,
                                              _("_Save"), _("_Cancel"));
      dialog.do_overwrite_confirmation = true;

      var folder = GLib.Environment.get_user_special_dir (GLib.UserDirectory.PICTURES);
      if (folder != null && GLib.FileUtils.test (folder, GLib.FileTest.IS_DIR)) {
        dialog.set_current_folder (folder);
      }
      var now = new GLib.DateTime.now_local ();
      dialog.set_current_name (_("Screenshot from %s.png").printf (now.format ("%Y-%m-%d %H-%M-%S")));

      if (dialog.run () == Gtk.ResponseType.ACCEPT) {
        var path = dialog.get_filename ();
        try {
          render ().save (path, "png");
          destroy ();
        } catch (GLib.Error e) {
          var error = new Gtk.MessageDialog (this, Gtk.DialogFlags.MODAL, Gtk.MessageType.ERROR,
                                             Gtk.ButtonsType.CLOSE,
                                             _("Could not save the screenshot: %s"), e.message);
          error.run ();
          error.destroy ();
        }
      }
      dialog.destroy ();
    }
  }
}
