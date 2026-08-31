#pragma once
#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>
#include <cstring>

// Observe CLIPBOARD, not PRIMARY (mouse selection). GTK reports owner changes
// on X11; GNOME Wayland uses the explicitly installed Shell companion instead.
struct ClipMonitor {
  FlMethodChannel* channel;
  GtkClipboard* clipboard;
  gulong handler;
  bool enabled;
};

static void clip_text_ready(GtkClipboard*, const gchar* text, gpointer data) {
  FlMethodChannel* channel = FL_METHOD_CHANNEL(data);
  if (!text || std::strlen(text) <= 65536) {
    g_autoptr(FlValue) value = text ? fl_value_new_string(text) : fl_value_new_null();
    fl_method_channel_invoke_method(channel, "clipboardChanged", value, nullptr, nullptr, nullptr);
  }
  g_object_unref(channel);
}

static void clip_owner_changed(GtkClipboard* clipboard, GdkEventOwnerChange*, gpointer data) {
  auto* monitor = static_cast<ClipMonitor*>(data);
  if (monitor->enabled)
    gtk_clipboard_request_text(clipboard, clip_text_ready, g_object_ref(monitor->channel));
}

static void clip_method(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* monitor = static_cast<ClipMonitor*>(data);
  const char* name = fl_method_call_get_name(call);
  if (std::strcmp(name, "start") == 0 || std::strcmp(name, "stop") == 0) {
    monitor->enabled = std::strcmp(name, "start") == 0;
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

static void clip_monitor_free(gpointer data) {
  auto* monitor = static_cast<ClipMonitor*>(data);
  g_signal_handler_disconnect(monitor->clipboard, monitor->handler);
  fl_method_channel_set_method_call_handler(monitor->channel, nullptr, nullptr, nullptr);
  g_object_unref(monitor->channel);
  delete monitor;
}

static void register_clip_monitor(FlView* view) {
  auto* monitor = new ClipMonitor{};
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  monitor->channel = fl_method_channel_new(fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "io.clipbridge/desktop", FL_METHOD_CODEC(codec));
  monitor->clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  monitor->handler = g_signal_connect(monitor->clipboard, "owner-change", G_CALLBACK(clip_owner_changed), monitor);
  fl_method_channel_set_method_call_handler(monitor->channel, clip_method, monitor, nullptr);
  g_object_set_data_full(G_OBJECT(view), "clipbridge-monitor", monitor, clip_monitor_free);
}
