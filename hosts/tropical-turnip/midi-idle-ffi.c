// Single-threaded bindings. Both handles live for the daemon's lifetime;
// disconnecting from the session bus releases any outstanding inhibitor.
#include <alsa/asoundlib.h>
#include <lean/lean.h>
#include <systemd/sd-bus.h>

static snd_seq_t *seq;
static int port;
static sd_bus *bus;

static lean_obj_res result(int status, uint32_t value) {
    if (status < 0)
        return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(strerror(-status))));
    return lean_io_result_mk_ok(lean_box_uint32(value));
}

lean_obj_res midi_open(lean_obj_arg world) {
    int r = snd_seq_open(&seq, "default", SND_SEQ_OPEN_INPUT, SND_SEQ_NONBLOCK);
    if (r < 0) return result(r, 0);
    snd_seq_set_client_name(seq, "midi-idle");
    port = snd_seq_create_simple_port(seq, "input", SND_SEQ_PORT_CAP_WRITE |
        SND_SEQ_PORT_CAP_SUBS_WRITE, SND_SEQ_PORT_TYPE_APPLICATION);
    if (port < 0) return result(port, 0);
    return result(sd_bus_open_user(&bus), 0);
}

lean_obj_res midi_subscribe(b_lean_obj_arg source, lean_obj_arg world) {
    snd_seq_addr_t addr;
    if (snd_seq_parse_address(seq, &addr, lean_string_cstr(source)) < 0)
        return result(0, 0); // device absent
    int r = snd_seq_connect_from(seq, port, addr.client, addr.port);
    return result(r == -EBUSY ? 0 : r, 1); // already subscribed
}

lean_obj_res midi_next(uint32_t timeout, lean_obj_arg world) {
    if (!snd_seq_event_input_pending(seq, 0)) {
        struct pollfd fd;
        int r = snd_seq_poll_descriptors(seq, &fd, 1, POLLIN);
        if (r != 1) return result(r < 0 ? r : -EIO, 0);
        r = poll(&fd, 1, timeout);
        if (r <= 0) return result(r, 0);
    }
    snd_seq_event_t *event;
    int r = snd_seq_event_input(seq, &event);
    if (r == -EAGAIN) return result(0, 0);
    if (r < 0) return result(r, 0);
    return result(0, event->type);
}

#define SAVER "org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver", "org.freedesktop.ScreenSaver"

lean_obj_res saver_inhibit(b_lean_obj_arg app, b_lean_obj_arg reason, lean_obj_arg world) {
    sd_bus_message *reply = NULL;
    uint32_t cookie = 0;
    int r = sd_bus_call_method(bus, SAVER, "Inhibit", NULL, &reply, "ss",
                               lean_string_cstr(app), lean_string_cstr(reason));
    if (r >= 0) r = sd_bus_message_read(reply, "u", &cookie);
    sd_bus_message_unref(reply);
    return result(r, cookie);
}

lean_obj_res saver_release(uint32_t cookie, lean_obj_arg world) {
    return result(sd_bus_call_method(bus, SAVER, "UnInhibit", NULL, NULL, "u", cookie), 0);
}
