"""Count real polkit challenges for one completed Claim. Only run in the test VM."""
import os
import sys

from gi.repository import Gio, GLib

POLKIT = 'org.freedesktop.PolicyKit1'
AUTHORITY = POLKIT + '.Authority'
AUTHORITY_PATH = '/org/freedesktop/PolicyKit1/Authority'
AGENT_PATH = '/test/CountingAgent'
AGENT_XML = '''<node><interface name="org.freedesktop.PolicyKit1.AuthenticationAgent">
  <method name="BeginAuthentication"><arg type="s" direction="in"/><arg type="s" direction="in"/>
    <arg type="s" direction="in"/><arg type="a{ss}" direction="in"/><arg type="s" direction="in"/>
    <arg type="a(sa{sv})" direction="in"/></method>
  <method name="CancelAuthentication"><arg type="s" direction="in"/></method>
</interface></node>'''


def main():
    mode, expected = sys.argv[1:]
    assert os.getuid() != 0 and os.path.exists('/etc/fprint-agent-test-vm')
    flags = (Gio.DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION if mode == 'interactive'
             else Gio.DBusCallFlags.NONE)
    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    challenges = []
    errors = []

    def handle(conn, sender, path, iface, method, params, invocation):
        if method == 'BeginAuthentication':
            challenges.append(params.unpack()[0])
            # Record only the action ID. Never ask for or accept credentials.
            invocation.return_dbus_error(POLKIT + '.Error.Cancelled', 'Cancelled by test agent')
        else:
            invocation.return_value(None)

    info = Gio.DBusNodeInfo.new_for_xml(AGENT_XML)
    bus.register_object(AGENT_PATH, info.interfaces[0], handle, None, None)
    start_time = int(open('/proc/self/stat').read().rsplit(')', 1)[1].split()[19])
    subject = ('unix-process', {'pid': GLib.Variant('u', os.getpid()),
                                'start-time': GLib.Variant('t', start_time),
                                'uid': GLib.Variant('i', os.getuid())})
    bus.call_sync(POLKIT, AUTHORITY_PATH, AUTHORITY, 'RegisterAuthenticationAgent',
                  GLib.Variant('((sa{sv})ss)', (subject, 'C', AGENT_PATH)), None,
                  Gio.DBusCallFlags.NONE, 5000, None)
    fp = 'net.reactivated.Fprint'
    device, = bus.call_sync(fp, '/net/reactivated/Fprint/Manager', fp + '.Manager',
                            'GetDefaultDevice', None, None, Gio.DBusCallFlags.NONE, 5000, None).unpack()
    loop = GLib.MainLoop()

    def completed(conn, result):
        try:
            conn.call_finish(result)
        except GLib.Error as e:
            errors.append(Gio.DBusError.get_remote_error(e))
        finally:
            loop.quit()

    bus.call(fp, device, fp + '.Device', 'Claim', GLib.Variant('(s)', ('',)), None,
             flags, 10000, None, completed)
    loop.run()
    print(f'{mode}: {challenges=} {errors=}', flush=True)
    assert errors == [fp + '.Error.PermissionDenied'], errors
    assert challenges == ['net.reactivated.fprint.device.enroll'] * int(expected), challenges


if __name__ == '__main__':
    main()
