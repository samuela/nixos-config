"""Exercise the packaged daemon on fprintd's private test bus and virtual reader."""
import unittest

import fprintd as fp


class InteractionTest(fp.FPrintdVirtualDeviceBaseTest):
    def test_claim_interaction(self):
        # Deny verify so Claim has to try its enroll fallback too. Neither
        # permission may become interactive unless the client opted into it.
        self._polkitd_obj.SetAllowed([], signature='as')
        for flags, expected in [(fp.Gio.DBusCallFlags.NONE, 0),
                                (fp.Gio.DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 1)]:
            with self.subTest(flags=flags):
                self._polkitd_obj.ClearCalls()
                with self.assertFprintError('PermissionDenied'):
                    self.device.call_sync('Claim', fp.GLib.Variant('(s)', ('',)), flags, 3000, None)
                calls = self._polkitd_obj.GetMethodCalls('CheckAuthorization')
                self.assertEqual([(str(args[1]), int(args[3]) & 1) for _, args in calls],
                                 [(fp.FprintDevicePermission.verify, expected),
                                  (fp.FprintDevicePermission.enroll, expected)])

        # After activation the existing retry can claim on verify alone.
        self._polkitd_obj.SetAllowed([fp.FprintDevicePermission.verify])
        self.device.Claim('(s)', '')
        self.device.Release()


if __name__ == '__main__':
    result = unittest.main(exit=False).result
    raise SystemExit(not result.wasSuccessful() or bool(result.skipped))
