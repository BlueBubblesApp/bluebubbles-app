#include "splash_screen.h"

#include <gtk/gtk.h>
#include <pango/pangocairo.h>

#include <climits>
#include <cstdlib>
#include <cstring>
#include <unistd.h>

namespace {

// Logical (unscaled) layout, mirroring windows/runner/splash_screen.cpp. A
// fixed box centered within whatever size the window happens to be; GTK applies
// the monitor scale factor to the Cairo context for us.
constexpr int kWindowH = 300;
constexpr int kIcon = 72;
constexpr int kIconTop = 40;
constexpr int kVersionTop = 124;
constexpr int kVersionHeight = 18;
constexpr int kVersionFont = 12;

// Progress bar for determinate steps, in the gap between the version line and
// the log. Absent (not an empty track) the rest of the time.
constexpr int kBarTop = 150;
constexpr int kBarWidth = 180;
constexpr int kBarHeight = 6;

// Rolling log of startup steps: bottom-aligned, oldest dimmest. Grows downward
// into the space below the version line — kWindowH stays 300 so everything
// above it keeps its position.
constexpr int kLogTop = 168;
constexpr int kLogLines = 6;
constexpr int kLogLine = 15;
constexpr int kLogFont = 11;

// Close button, pinned to the top-right corner (not part of the centered box).
//
// Revealed by silence rather than by a wall clock: startup names every step it
// enters, and the slow ones (database migrations) report progress per batch, so
// a gap this long means startup is wedged, not merely busy. Work in progress
// therefore never offers the user a way to interrupt it. A hard crash takes
// this window down with it, so "stopped reporting" is the only failure mode the
// splash can observe — and it's the one that otherwise needs a kill(1).
constexpr int kCloseSize = 28;
constexpr int kCloseMargin = 6;
constexpr int kCloseGlyph = 10;
constexpr int kStallCloseMs = 30000;

constexpr int kStallReportMs = 15000;
constexpr int kStallPollMs = 500;
constexpr int kSlowTop = 270;
constexpr int kSlowHeight = 18;
constexpr int kSlowFont = 11;
constexpr char kSlowLine1[] = "Taking longer than usual?";
constexpr char kSlowLine2[] = "Click here to report it.";
constexpr char kSlowUrl[] = "https://github.com/BlueBubblesApp/bluebubbles-app/issues/new/choose";

GtkWidget* g_area = nullptr;
GdkPixbuf* g_icon = nullptr;
guint g_stall_poll_id = 0;

// Last sign of life from the Dart side — any status or progress push, whether
// or not it changed what's drawn. Set when the splash is created so a startup
// that dies before its first push still counts as stalled.
gint64 g_last_activity_us = 0;
bool g_dark = true;
bool g_close_hot = false;
bool g_show_close = false;
bool g_show_slow = false;
bool g_url_hot = false;

// Bounds of the drawn issues-URL line, in widget coordinates, measured during
// the draw so the click and hover tests match what is on screen.
double g_url_x = 0, g_url_y = 0, g_url_w = 0;

// Fixed buffers keep the pre-engine splash independent of the C++ runtime and
// avoid heap work while the allocator and Flutter engine are starting up.
char g_log_lines[kLogLines][256] = {"Starting..."};
int g_log_count = 1;
char g_version_line[128] = "";

// 0..1 while a long determinate step is running, < 0 the rest of the time.
double g_progress = -1.0;

// Reads the app's persisted theme choice from shared_preferences.json, which
// path_provider puts under the XDG data dir in a folder named for the app id —
// not the "bluebubbles" folder next to it that holds the DB. Returns 1 dark,
// 0 light, -1 system/unknown (caller falls back to GTK detection).
int ReadPrefsDark() {
  char path[PATH_MAX];
  g_snprintf(path, sizeof(path), "%s/%s/shared_preferences.json", g_get_user_data_dir(),
             APPLICATION_ID);
  gchar* contents = nullptr;
  if (!g_file_get_contents(path, &contents, nullptr, nullptr)) return -1;
  int result = -1;
  // adaptive_theme stores {"theme_mode":N,...}: 0 light, 1 dark, 2 system.
  char* pref = strstr(contents, "adaptive_theme_preferences");
  if (pref != nullptr) {
    char* mode = strstr(pref, "theme_mode");
    char* colon = mode != nullptr ? strchr(mode, ':') : nullptr;
    if (colon != nullptr) {
      int value = atoi(colon + 1);
      if (value == 0 || value == 1) result = value;
    }
  }
  g_free(contents);
  return result;
}

// Matches the app's light/dark choice: prefers the persisted theme_mode, and
// for system mode (or before first launch) honors prefer-dark / sniffs the
// GTK theme name.
bool IsDarkMode() {
  int prefs = ReadPrefsDark();
  if (prefs >= 0) return prefs == 1;
  GtkSettings* settings = gtk_settings_get_default();
  if (settings == nullptr) return true;
  gboolean prefer_dark = FALSE;
  gchar* theme = nullptr;
  g_object_get(settings, "gtk-application-prefer-dark-theme", &prefer_dark,
               "gtk-theme-name", &theme, nullptr);
  bool dark = prefer_dark;
  if (!dark && theme != nullptr) {
    gchar* lower = g_ascii_strdown(theme, -1);
    dark = strstr(lower, "dark") != nullptr;
    g_free(lower);
  }
  g_free(theme);
  return dark;
}

// Fills `out` with the directory of the running binary. Returns false if it
// can't be determined.
bool ExeDir(char* out, size_t n) {
  char exe[PATH_MAX];
  ssize_t len = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
  if (len <= 0) return false;
  exe[len] = '\0';
  char* slash = strrchr(exe, '/');
  if (slash == nullptr) return false;
  size_t dir_len = static_cast<size_t>(slash - exe);
  if (dir_len >= n) return false;
  memcpy(out, exe, dir_len);
  out[dir_len] = '\0';
  return true;
}

// Reads the app version from the bundle's version.json (patched to the release
// version by linux/build.sh). Fills `out`, returns false if unavailable.
bool ReadBundleVersion(char* out, size_t n) {
  char dir[PATH_MAX];
  if (!ExeDir(dir, sizeof(dir))) return false;
  char path[PATH_MAX];
  g_snprintf(path, sizeof(path), "%s/data/flutter_assets/version.json", dir);
  gchar* contents = nullptr;
  if (!g_file_get_contents(path, &contents, nullptr, nullptr)) return false;
  // Minimal extraction of the version JSON field — no parser needed. Flutter
  // writes this file pretty-printed, so tolerate whitespace around the colon.
  bool ok = false;
  const char* key = "\"version\"";
  char* start = strstr(contents, key);
  if (start != nullptr) {
    start += strlen(key);
    while (g_ascii_isspace(*start)) ++start;
    if (*start == ':') {
      ++start;
      while (g_ascii_isspace(*start)) ++start;
      if (*start == '"') {
        ++start;
        char* end = strchr(start, '"');
        if (end != nullptr && static_cast<size_t>(end - start) < n) {
          memcpy(out, start, end - start);
          out[end - start] = '\0';
          ok = true;
        }
      }
    }
  }
  g_free(contents);
  return ok;
}

void BuildVersionLine(char* out, size_t n) {
  char version[64];
  if (!ReadBundleVersion(version, sizeof(version))) {
    g_strlcpy(version, "?", sizeof(version));
  }
  const char* tag = "";
  if (g_getenv("FLATPAK_ID") != nullptr) {
    tag = " (Flatpak)";
  } else if (g_strcmp0(g_getenv("SNAP_NAME"), "bluebubbles") == 0) {  // Same check as isSnap in Dart
    tag = " (Snap)";
  }
  g_snprintf(out, n, "v%s%s", version, tag);
}

// Loads the bundled app icon, or nullptr if not found (splash renders without).
GdkPixbuf* LoadIcon() {
  char dir[PATH_MAX];
  if (!ExeDir(dir, sizeof(dir))) return nullptr;
  char path[PATH_MAX];
  g_snprintf(path, sizeof(path), "%s/data/flutter_assets/assets/icon/icon.png", dir);
  GError* error = nullptr;
  GdkPixbuf* pixbuf = gdk_pixbuf_new_from_file(path, &error);
  if (error != nullptr) {
    g_error_free(error);
    return nullptr;
  }
  return pixbuf;
}

// Rounded-end rectangle — cairo has no primitive for one.
void FillPill(cairo_t* cr, double x, double y, double width, double height, double radius) {
  cairo_new_sub_path(cr);
  cairo_arc(cr, x + width - radius, y + radius, radius, -G_PI / 2, G_PI / 2);
  cairo_arc(cr, x + radius, y + radius, radius, G_PI / 2, 3 * G_PI / 2);
  cairo_close_path(cr);
  cairo_fill(cr);
}

// Draws the text and returns its rendered pixel width, for hit-testing.
int DrawCenteredText(cairo_t* cr, const char* text, int top, int height,
                     int font_size, double alpha, int width, bool link = false) {
  PangoLayout* layout = pango_cairo_create_layout(cr);
  PangoFontDescription* desc = pango_font_description_from_string("Sans");
  pango_font_description_set_absolute_size(desc, font_size * PANGO_SCALE);
  pango_layout_set_font_description(layout, desc);
  pango_font_description_free(desc);

  pango_layout_set_text(layout, text, -1);
  pango_layout_set_width(layout, width * PANGO_SCALE);
  pango_layout_set_alignment(layout, PANGO_ALIGN_CENTER);
  pango_layout_set_ellipsize(layout, PANGO_ELLIPSIZE_END);

  int text_w = 0;
  int text_h = 0;
  pango_layout_get_pixel_size(layout, &text_w, &text_h);

  // Links get the brand blue so they read as clickable; everything else is the
  // foreground color at some alpha.
  double channel = g_dark ? 1.0 : 0.0;
  if (link) {
    cairo_set_source_rgba(cr, 25 / 255.0, 130 / 255.0, 252 / 255.0, alpha);
  } else {
    cairo_set_source_rgba(cr, channel, channel, channel, alpha);
  }
  cairo_move_to(cr, 0, top + (height - text_h) / 2.0);
  pango_cairo_show_layout(cr, layout);
  g_object_unref(layout);
  return text_w;
}

gboolean OnDraw(GtkWidget* widget, cairo_t* cr, gpointer user_data) {
  (void)user_data;
  int w = gtk_widget_get_allocated_width(widget);
  int h = gtk_widget_get_allocated_height(widget);

  // Opaque background hides the FlView underneath until the splash is removed.
  if (g_dark) {
    cairo_set_source_rgb(cr, 28 / 255.0, 28 / 255.0, 30 / 255.0);
  } else {
    cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
  }
  cairo_paint(cr);

  // Vertically center the fixed-height layout within the real widget height.
  double oy = (h - kWindowH) / 2.0;
  if (oy < 0) oy = 0;
  cairo_save(cr);
  cairo_translate(cr, 0, oy);

  if (g_icon != nullptr) {
    int iw = gdk_pixbuf_get_width(g_icon);
    int ih = gdk_pixbuf_get_height(g_icon);
    int longest = iw > ih ? iw : ih;
    if (longest > 0) {
      double scale = static_cast<double>(kIcon) / longest;
      cairo_save(cr);
      cairo_translate(cr, (w - iw * scale) / 2.0, kIconTop);
      cairo_scale(cr, scale, scale);
      gdk_cairo_set_source_pixbuf(cr, g_icon, 0, 0);
      cairo_paint(cr);
      cairo_restore(cr);
    }
  }

  DrawCenteredText(cr, g_version_line, kVersionTop, kVersionHeight, kVersionFont, 0.47, w);

  if (g_progress >= 0.0) {
    double channel = g_dark ? 1.0 : 0.0;
    double x = (w - kBarWidth) / 2.0;
    double radius = kBarHeight / 2.0;
    cairo_set_source_rgba(cr, channel, channel, channel, 0.18);
    FillPill(cr, x, kBarTop, kBarWidth, kBarHeight, radius);
    cairo_set_source_rgb(cr, 25 / 255.0, 130 / 255.0, 252 / 255.0);
    // Never narrower than the cap: a sliver of pill reads as "starting", where
    // a clipped one reads as a rendering bug.
    double fill_w = kBarWidth * (g_progress > 1.0 ? 1.0 : g_progress);
    FillPill(cr, x, kBarTop, fill_w < kBarHeight ? kBarHeight : fill_w, kBarHeight, radius);
  }

  // Bottom-aligned so the current step holds one spot and older ones stack
  // upward as they dim, rather than the live line crawling down the block.
  for (int i = 0; i < g_log_count; i++) {
    int age = g_log_count - 1 - i;  // 0 == newest
    double alpha = 0.78 - age * (0.78 - 0.27) / (kLogLines > 1 ? kLogLines - 1 : 1);
    int top = kLogTop + (kLogLines - g_log_count + i) * kLogLine;
    DrawCenteredText(cr, g_log_lines[i], top, kLogLine, kLogFont, alpha, w);
  }

  if (g_show_slow) {
    DrawCenteredText(cr, kSlowLine1, kSlowTop, kSlowHeight, kSlowFont, 0.51, w);
    g_url_w = DrawCenteredText(cr, kSlowLine2, kSlowTop + kSlowHeight, kSlowHeight, kSlowFont,
                               g_url_hot ? 1.0 : 0.8, w, true);
    g_url_x = (w - g_url_w) / 2.0;
    g_url_y = oy + kSlowTop + kSlowHeight;
  } else {
    g_url_w = 0;
  }

  cairo_restore(cr);

  if (!g_show_close) return FALSE;

  // Close button "x", with a subtle disc behind it while hovered.
  double cx = w - kCloseMargin - kCloseSize / 2.0;
  double cy = kCloseMargin + kCloseSize / 2.0;
  double a = kCloseGlyph / 2.0;
  double channel = g_dark ? 1.0 : 0.0;
  if (g_close_hot) {
    cairo_set_source_rgba(cr, channel, channel, channel, 0.15);
    cairo_arc(cr, cx, cy, kCloseSize / 2.0, 0, 2 * G_PI);
    cairo_fill(cr);
  }
  cairo_set_source_rgba(cr, channel, channel, channel, g_close_hot ? 0.92 : 0.59);
  cairo_set_line_width(cr, 2);
  cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
  cairo_move_to(cr, cx - a, cy - a);
  cairo_line_to(cr, cx + a, cy + a);
  cairo_move_to(cr, cx - a, cy + a);
  cairo_line_to(cr, cx + a, cy - a);
  cairo_stroke(cr);

  return FALSE;
}

bool InCloseButton(GtkWidget* widget, double x, double y) {
  if (!g_show_close) return false;
  double left = gtk_widget_get_allocated_width(widget) - kCloseMargin - kCloseSize;
  return x >= left && x <= left + kCloseSize && y >= kCloseMargin &&
         y <= kCloseMargin + kCloseSize;
}

bool InUrl(double x, double y) {
  return g_url_w > 0 && x >= g_url_x - 4 && x <= g_url_x + g_url_w + 4 && y >= g_url_y - 3 &&
         y <= g_url_y + kSlowHeight + 3;
}

void SetHot(GtkWidget* widget, bool close_hot, bool url_hot) {
  if (g_close_hot == close_hot && g_url_hot == url_hot) return;
  g_close_hot = close_hot;
  g_url_hot = url_hot;
  GdkWindow* win = gtk_widget_get_window(widget);
  if (win != nullptr) {
    GdkCursor* cursor = close_hot || url_hot
                            ? gdk_cursor_new_from_name(gdk_window_get_display(win), "pointer")
                            : nullptr;
    gdk_window_set_cursor(win, cursor);
    if (cursor != nullptr) g_object_unref(cursor);
  }
  gtk_widget_queue_draw(widget);
}

// What both the close button and Escape do, once the close button is showing.
// The user gave up, and startup may be wedged — exit hard rather than asking it
// to unwind.
void Dismiss() { _exit(0); }

gboolean OnButtonPress(GtkWidget* widget, GdkEventButton* event, gpointer user_data) {
  (void)user_data;
  if (InUrl(event->x, event->y)) {
    // gtk_show_uri_on_window rather than g_app_info_launch_default_for_uri: it
    // goes through the desktop portal where there is one, instead of picking a
    // handler straight out of the mime database.
    GtkWidget* top = gtk_widget_get_toplevel(widget);
    gtk_show_uri_on_window(GTK_IS_WINDOW(top) ? GTK_WINDOW(top) : nullptr, kSlowUrl, event->time,
                           nullptr);
    return TRUE;
  }
  if (InCloseButton(widget, event->x, event->y)) {
    Dismiss();
    return TRUE;
  }
  return FALSE;
}

gboolean OnMotion(GtkWidget* widget, GdkEventMotion* event, gpointer user_data) {
  (void)user_data;
  SetHot(widget, InCloseButton(widget, event->x, event->y), InUrl(event->x, event->y));
  return FALSE;
}

gboolean OnLeave(GtkWidget* widget, GdkEventCrossing* event, gpointer user_data) {
  (void)event;
  (void)user_data;
  SetHot(widget, false, false);
  return FALSE;
}

gboolean OnKeyPress(GtkWidget* widget, GdkEventKey* event, gpointer user_data) {
  (void)widget;
  (void)user_data;
  // Held back by the same reveal the close button waits on.
  if (event->keyval != GDK_KEY_Escape || !g_show_close) return FALSE;
  Dismiss();
  return TRUE;
}

// The splash is a widget rather than a window, so Escape has to be caught on
// the toplevel — which it only has once realized. Connected with
// connect_object so the handler dies with the drawing area.
void OnRealize(GtkWidget* widget, gpointer user_data) {
  (void)user_data;
  GtkWidget* top = gtk_widget_get_toplevel(widget);
  if (!GTK_IS_WINDOW(top)) return;
  g_signal_connect_object(top, "key-press-event", G_CALLBACK(OnKeyPress), widget,
                          static_cast<GConnectFlags>(0));
}

// Polls how long the Dart side has been quiet. Both affordances hide again if
// startup recovers and starts reporting: the app isn't stuck after all.
gboolean OnStallPoll(gpointer user_data) {
  (void)user_data;
  gint64 stalled_ms = (g_get_monotonic_time() - g_last_activity_us) / 1000;
  bool show_close = stalled_ms >= kStallCloseMs;
  bool show_slow = stalled_ms >= kStallReportMs;
  if (show_close == g_show_close && show_slow == g_show_slow) return G_SOURCE_CONTINUE;
  g_show_close = show_close;
  g_show_slow = show_slow;
  if (!g_show_close) g_close_hot = false;
  if (!g_show_slow) g_url_hot = false;
  if (g_area != nullptr) gtk_widget_queue_draw(g_area);
  return G_SOURCE_CONTINUE;
}

}  // namespace

GtkWidget* create_splash_widget() {
  g_dark = IsDarkMode();
  BuildVersionLine(g_version_line, sizeof(g_version_line));
  g_icon = LoadIcon();

  g_area = gtk_drawing_area_new();
  gtk_widget_set_halign(g_area, GTK_ALIGN_FILL);
  gtk_widget_set_valign(g_area, GTK_ALIGN_FILL);
  gtk_widget_set_hexpand(g_area, TRUE);
  gtk_widget_set_vexpand(g_area, TRUE);
  g_signal_connect(G_OBJECT(g_area), "draw", G_CALLBACK(OnDraw), nullptr);
  // A drawing area gets no pointer events unless it asks for them.
  gtk_widget_add_events(g_area, GDK_BUTTON_PRESS_MASK | GDK_POINTER_MOTION_MASK |
                                    GDK_LEAVE_NOTIFY_MASK);
  g_signal_connect(G_OBJECT(g_area), "button-press-event", G_CALLBACK(OnButtonPress), nullptr);
  g_signal_connect(G_OBJECT(g_area), "motion-notify-event", G_CALLBACK(OnMotion), nullptr);
  g_signal_connect(G_OBJECT(g_area), "leave-notify-event", G_CALLBACK(OnLeave), nullptr);
  g_signal_connect(G_OBJECT(g_area), "realize", G_CALLBACK(OnRealize), nullptr);
  gtk_widget_show(g_area);

  g_last_activity_us = g_get_monotonic_time();
  g_stall_poll_id = g_timeout_add(kStallPollMs, OnStallPoll, nullptr);
  return g_area;
}

void set_splash_status(const char* status) {
  if (status == nullptr) return;
  // Stamped before the dedupe below: a repeated status is still proof the Dart
  // side is running, even though it changes nothing on screen.
  g_last_activity_us = g_get_monotonic_time();
  if (g_log_count > 0 && strcmp(g_log_lines[g_log_count - 1], status) == 0) return;  // nothing changed
  if (g_log_count == kLogLines) {
    memmove(g_log_lines[0], g_log_lines[1], sizeof(g_log_lines) - sizeof(g_log_lines[0]));
    g_log_count--;
  }
  g_strlcpy(g_log_lines[g_log_count++], status, sizeof(g_log_lines[0]));
  if (g_area != nullptr) gtk_widget_queue_draw(g_area);
}

void set_splash_progress(double progress) {
  g_last_activity_us = g_get_monotonic_time();
  g_progress = progress;
  if (g_area != nullptr) gtk_widget_queue_draw(g_area);
}

void close_splash_screen() {
  if (g_stall_poll_id != 0) {
    g_source_remove(g_stall_poll_id);
    g_stall_poll_id = 0;
  }
  if (g_area != nullptr) {
    // Deferred: closeSplash can be dispatched while FlView's draw blocks for a
    // frame inside the overlay's draw, and destroying now frees a child mid-draw.
    g_idle_add_once([](gpointer area) { gtk_widget_destroy(GTK_WIDGET(area)); }, g_area);
    g_area = nullptr;
  }
  if (g_icon != nullptr) {
    g_object_unref(g_icon);
    g_icon = nullptr;
  }
}

bool splash_is_dark_mode() {
  return g_area != nullptr ? g_dark : IsDarkMode();
}
