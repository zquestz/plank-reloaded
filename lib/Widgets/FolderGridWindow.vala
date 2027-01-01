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

namespace Plank {
  /**
   * One launcher of a folder shown in its grid popup.
   */
  internal class FolderGridEntry : GLib.Object {
    public string text { get; construct; }
    public string icon { get; construct; }
    public GLib.File file { get; construct; }

    public FolderGridEntry (string text, string icon, GLib.File file) {
      GLib.Object (text: text, icon: icon, file: file);
    }
  }

  /**
   * A popup that shows the launchers of a folder on the dock as a grid of
   * icons next to its dock item, the way a stack opens. It takes the look of
   * the theme's popovers, and its icons the dock's icon size.
   */
  internal class FolderGridWindow : Gtk.Window {
    // The space between the item, at its full zoom, and the popup, as for
    // tooltips and window previews
    const int GAP = 10;
    const int PADDING = 8;
    const int TILE_SPACING = 2;
    const int TILE_PADDING = 6;
    // How far a hovered tile's icon lightens toward white
    const double HOVER_BRIGHTEN = 0.18;
    const int LABEL_SIDE_PADDING = 5;
    const string LABEL_CLASS = "plank-folder-grid-name";
    const string HOVERED_CLASS = "hovered";
    // The most launcher icons kept between openings
    const int ICON_CACHE_LIMIT = 512;
    // The most columns a grid takes, however much room there is
    const int MAX_COLUMNS = 8;
    // The room the theme's frame and the scrollbar may take, kept free when
    // fitting the grid into the room there is
    const int FRAME_ALLOWANCE = 24;

    static construct
    {
      set_accessible_role (Atk.Role.PANEL);
      set_css_name ("popover");
    }

    /**
     * Emitted when a launcher's tile is clicked.
     *
     * @param file the launcher's .desktop file
     */
    public signal void activated (GLib.File file);

    /**
     * Emitted when the button to open the folder itself is clicked.
     */
    public signal void open_folder_requested ();

    /**
     * The area the popup was last placed in, in logical pixels, as it was
     * computed rather than read back from the window.
     */
    internal Gdk.Rectangle shown_region { get; private set; }

    Gtk.Label title_label;
    Gtk.ScrolledWindow scroller;
    Gtk.Grid grid;
    Gtk.Button open_button;

    public FolderGridWindow () {
      GLib.Object (type: Gtk.WindowType.POPUP, type_hint: Gdk.WindowTypeHint.POPUP_MENU);
    }

    construct
    {
      app_paintable = true;
      resizable = false;

      unowned Gdk.Screen screen = get_screen ();
      set_visual (screen.get_rgba_visual () ?? screen.get_system_visual ());

      get_style_context ().add_class (Gtk.STYLE_CLASS_BACKGROUND);
      install_style (screen);
      // The theme outlives the popup, so the handler goes with the popup
      unowned Gtk.IconTheme icon_theme = Gtk.IconTheme.get_for_screen (screen);
      icon_theme.changed.connect (icon_theme_changed);
      destroy.connect (() => icon_theme.changed.disconnect (icon_theme_changed));

      var layout = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
      layout.margin = PADDING;
      add (layout);

      title_label = new Gtk.Label (null);
      title_label.ellipsize = Pango.EllipsizeMode.END;
      // Long names are cut to the grid's width rather than widen it
      title_label.max_width_chars = 1;
      title_label.hexpand = true;
      var attributes = new Pango.AttrList ();
      attributes.insert (Pango.attr_weight_new (Pango.Weight.BOLD));
      title_label.attributes = attributes;
      layout.pack_start (title_label, false, false, 0);

      scroller = new Gtk.ScrolledWindow (null, null);
      scroller.hscrollbar_policy = Gtk.PolicyType.NEVER;
      scroller.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
      scroller.shadow_type = Gtk.ShadowType.NONE;
      scroller.propagate_natural_width = true;
      scroller.propagate_natural_height = true;
      layout.pack_start (scroller, true, true, 0);

      grid = new Gtk.Grid ();
      grid.row_spacing = TILE_SPACING;
      grid.column_spacing = TILE_SPACING;
      grid.column_homogeneous = true;
      grid.row_homogeneous = true;
      grid.halign = Gtk.Align.CENTER;
      scroller.add (grid);

      layout.pack_start (new Gtk.Separator (Gtk.Orientation.HORIZONTAL), false, false, 0);

      open_button = new Gtk.Button.with_mnemonic (_("_Open in File Browser"));
      open_button.relief = Gtk.ReliefStyle.NONE;
      open_button.can_focus = false;
      open_button.clicked.connect (() => open_folder_requested ());
      layout.pack_start (open_button, false, false, 0);

      layout.show_all ();
    }

    /**
     * Shows a folder's launchers next to its dock item, in their order, in
     * place of those shown before. All geometry is in logical pixels.
     *
     * @param folder_name the folder's name, shown as the popup's title
     * @param entries the folder's launchers
     * @param position the dock's position
     * @param anchor_x the x coordinate of the item's tooltip anchor
     * @param anchor_y the y coordinate of the item's tooltip anchor
     * @param area the dock's area, the monitor or its work area
     * @param icon_size the dock's icon size, which the tiles' icons take
     */
    public void show_entries (string folder_name, Gee.List<FolderGridEntry> entries,
                              Gtk.PositionType position, int anchor_x, int anchor_y,
                              Gdk.Rectangle area, int icon_size) {
      clear_tiles ();

      title_label.set_text (folder_name);

      int width, height;
      compute_preview_space (out width, out height, position, anchor_x, anchor_y, GAP, area);

      var tile_width = int.max (88, icon_size + 48);
      var fitting = (width - 2 * PADDING - FRAME_ALLOWANCE + TILE_SPACING) / (tile_width + TILE_SPACING);
      var columns = compute_folder_grid_columns (entries.size, MAX_COLUMNS, fitting);
      var scale = get_scale_factor ();

      if (entries.is_empty) {
        var empty = new Gtk.Label (_("Empty Directory"));
        empty.sensitive = false;
        empty.margin = 12;
        grid.attach (empty, 0, 0, 1, 1);
      }

      for (var i = 0; i < entries.size; i++)
        grid.attach (create_tile (entries[i], icon_size, tile_width, scale), i % columns, i / columns, 1, 1);

      grid.show_all ();

      // The grid scrolls rather than run past the room there is; the rest
      // of the popup is measured as it is now, with its title and button
      int title_height, button_height;
      title_label.get_preferred_height (null, out title_height);
      open_button.get_preferred_height (null, out button_height);
      var chrome = 2 * PADDING + title_height + button_height + 3 * 6 + 2 + FRAME_ALLOWANCE;
      scroller.max_content_height = int.max (icon_size * 2, height - chrome);
      scroller.max_content_width = int.max (tile_width, width - 2 * PADDING - FRAME_ALLOWANCE);

      // realize and show the window early to be able to move it, as
      // HoverWindow does
      show ();

      Gtk.Requisition natural;
      get_preferred_size (null, out natural);
      resize (natural.width, natural.height);

      int x, y;
      compute_preview_position (out x, out y, position, anchor_x, anchor_y,
                                natural.width, natural.height, GAP, area);
      move (x, y);

      shown_region = { x, y, natural.width, natural.height };
    }

    /**
     * Hides the popup and drops its tiles, with their images.
     */
    internal void clear () {
      hide ();
      clear_tiles ();
    }

    void clear_tiles () {
      foreach (unowned Gtk.Widget child in grid.get_children ())
        child.destroy ();
    }

    Gtk.Widget create_tile (FolderGridEntry entry, int icon_size, int tile_width, int scale) {
      // A tile has no frame of its own: hovered, its name gets a light
      // background and its icon brightens, as items do in file managers
      var tile = new Gtk.EventBox ();
      tile.visible_window = false;
      tile.set_size_request (tile_width, -1);
      tile.add_events (Gdk.EventMask.ENTER_NOTIFY_MASK | Gdk.EventMask.LEAVE_NOTIFY_MASK
                       | Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK);

      var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
      box.margin_top = TILE_PADDING;
      box.margin_bottom = TILE_PADDING;
      tile.add (box);

      var icons = get_tile_icons (entry.icon, icon_size * scale);
      var normal_icon = Gdk.cairo_surface_create_from_pixbuf (icons.normal, scale, null);
      var hovered_icon = Gdk.cairo_surface_create_from_pixbuf (icons.hovered, scale, null);
      var image = new Gtk.Image.from_surface (normal_icon);
      image.set_size_request (icon_size, icon_size);
      box.pack_start (image, false, false, 0);

      var label = new Gtk.Label (entry.text);
      label.justify = Gtk.Justification.CENTER;
      label.wrap = true;
      label.wrap_mode = Pango.WrapMode.WORD_CHAR;
      label.lines = 2;
      label.ellipsize = Pango.EllipsizeMode.END;
      label.halign = Gtk.Align.CENTER;
      label.get_style_context ().add_class (LABEL_CLASS);
      // The label wraps at the tile's width but is no wider than its text,
      // so the hover background hugs the name
      var metrics = label.get_pango_context ().get_metrics (null, null);
      var char_width = int.max (1, metrics.get_approximate_char_width () / Pango.SCALE);
      label.max_width_chars = int.max (4, (tile_width - 2 * LABEL_SIDE_PADDING - 4) / char_width);
      box.pack_start (label, false, false, 0);

      // The whole name shows as a tooltip only when the label cuts it short
      tile.has_tooltip = true;
      tile.query_tooltip.connect ((x, y, keyboard, tooltip) => {
        if (!label.get_layout ().is_ellipsized ())
          return false;
        tooltip.set_text (label.get_text ());
        return true;
      });

      tile.enter_notify_event.connect ((event) => {
        if (event.detail != Gdk.NotifyType.INFERIOR) {
          image.set_from_surface (hovered_icon);
          label.get_style_context ().add_class (HOVERED_CLASS);
        }
        return Gdk.EVENT_PROPAGATE;
      });

      tile.leave_notify_event.connect ((event) => {
        if (event.detail != Gdk.NotifyType.INFERIOR) {
          image.set_from_surface (normal_icon);
          label.get_style_context ().remove_class (HOVERED_CLASS);
        }
        return Gdk.EVENT_PROPAGATE;
      });

      var file = entry.file;
      tile.button_release_event.connect ((event) => {
        // Only a click released on the tile it began on counts
        Gtk.Allocation allocation;
        tile.get_allocation (out allocation);
        if (event.button == Gdk.BUTTON_PRIMARY
            && event.x >= 0 && event.x < allocation.width
            && event.y >= 0 && event.y < allocation.height)
          activated (file);
        return Gdk.EVENT_STOP;
      });

      return tile;
    }

    /**
     * A launcher's icon as a tile shows it, and lightened for hovering.
     */
    class TileIcons {
      public Gdk.Pixbuf normal;
      public Gdk.Pixbuf hovered;
    }

    // Loading an icon from the theme takes milliseconds, which a folder with
    // many launchers would pay on every opening, so the icons are kept
    Gee.HashMap<string, TileIcons> icon_cache = new Gee.HashMap<string, TileIcons> ();

    TileIcons get_tile_icons (string icon, int size) {
      var key = "%d:%s".printf (size, icon);
      var icons = icon_cache.get (key);
      if (icons != null)
        return icons;

      // A plain bound on the memory kept, rather than tracking use
      if (icon_cache.size >= ICON_CACHE_LIMIT)
        icon_cache.clear ();

      icons = new TileIcons ();
      icons.normal = DrawingService.load_icon (icon, size, size);
      icons.hovered = brighten (icons.normal, HOVER_BRIGHTEN);
      icon_cache.set (key, icons);

      return icons;
    }

    void icon_theme_changed () {
      icon_cache.clear ();
    }

    /**
     * Lightens an icon toward white, keeping its transparency.
     *
     * @param source the icon
     * @param amount how far toward white, from 0 to 1
     * @return a lightened copy
     */
    static Gdk.Pixbuf brighten (Gdk.Pixbuf source, double amount) {
      var result = source.copy ();
      if (result.bits_per_sample != 8 || result.colorspace != Gdk.Colorspace.RGB)
        return result;

      unowned uint8[] pixels = result.get_pixels_with_length ();
      var channels = result.n_channels;
      var stride = result.rowstride;
      var width = result.width;
      var height = result.height;

      for (var y = 0; y < height; y++) {
        var row = y * stride;
        for (var x = 0; x < width; x++) {
          var offset = row + x * channels;
          for (var c = 0; c < 3; c++) {
            var value = pixels[offset + c];
            pixels[offset + c] = (uint8) (value + (255 - value) * amount);
          }
        }
      }

      return result;
    }

    // The tiles' styling, once per screen: a rounded hover background in the
    // theme's selection color, faint as file managers show a hovered item
    static bool style_installed = false;

    static void install_style (Gdk.Screen screen) {
      if (style_installed)
        return;

      style_installed = true;

      var provider = new Gtk.CssProvider ();
      try {
        provider.load_from_data ((""".%s { border-radius: 4px; padding: 1px %dpx; }
                                  .%s.%s { background-color: alpha(@theme_selected_bg_color, 0.3); }""")
                                 .printf (LABEL_CLASS, LABEL_SIDE_PADDING, LABEL_CLASS, HOVERED_CLASS));
        Gtk.StyleContext.add_provider_for_screen (screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
      } catch (Error e) {
        warning ("Unable to load the folder grid's style: %s", e.message);
      }
    }

    /**
     * {@inheritDoc}
     */
    public override bool draw (Cairo.Context cr) {
      draw_tooltip_window (this, cr);

      return base.draw (cr);
    }
  }
}
