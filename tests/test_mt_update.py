"""Exercise file replacement, personal data preservation and rollback in isolation."""
from pathlib import Path
import tempfile
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'mt'))
import update


class TestUpdate(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.work = Path(tmp.name).resolve()
        self.game = self.work/'Game'
        self.game.mkdir()
        self.rel = Path('gamedata/scripts/coop.script')
        self.original = self.game/self.rel
        self.original.parent.mkdir(parents=True)
        self.original.write_bytes(b'old')
        self.save = self.game/'appdata/savedgames/team.xrr_peers'
        self.save.parent.mkdir(parents=True)
        self.save.write_bytes(b'peers')
        self.next = self.work/'candidate'
        self.next.write_bytes(b'new')
        override = patch.object(update, 'work', self.work)
        override.start()
        self.addCleanup(override.stop)

    def test_apply_and_repeat(self):
        with patch.object(update, 'verify_game') as check:
            update.apply(self.game, {self.rel:self.next})
            update.apply(self.game, {self.rel:self.next})
            self.assertEqual(check.call_count, 2)
        self.assertEqual(self.original.read_bytes(), b'new')
        self.assertEqual(self.save.read_bytes(), b'peers')
        backups = list((self.work/'backups').glob('*/old/gamedata/scripts/coop.script'))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), b'old')

    def test_rollback(self):
        extra = Path('bin/test.dll')
        with patch.object(update, 'verify_game', side_effect=ValueError('bad stage')):
            with self.assertRaisesRegex(ValueError, 'bad stage'):
                update.apply(self.game, {self.rel:self.next, extra:self.next})
        self.assertEqual(self.original.read_bytes(), b'old')
        self.assertFalse((self.game/extra).exists())
        self.assertEqual(self.save.read_bytes(), b'peers')

    def test_protected(self):
        for rel in ('appdata/savedgames/team.xrr_peers', 'gamedata/../appdata/user.ltx', 'bin/C:relative'):
            with self.assertRaisesRegex(ValueError, 'Unsafe path'):
                update.apply(self.game, {Path(rel):self.next})
        self.assertEqual(self.save.read_bytes(), b'peers')


if __name__ == '__main__':
    unittest.main()
