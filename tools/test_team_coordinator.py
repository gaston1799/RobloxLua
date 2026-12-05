import importlib.util
import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

spec = importlib.util.spec_from_file_location("team_coordinator", Path(__file__).with_name("team-coordinator.py"))
coordinator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(coordinator)


class TeamTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        coordinator.STATE_FILE = Path(self.directory.name) / "roster.json"
        coordinator.TOKEN = "test-token-123456789"
        coordinator.roster = {"leader": None, "members": {}}
        coordinator.presence.clear()
        self.server = coordinator.ThreadingHTTPServer(("127.0.0.1", 0), coordinator.Handler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.url = "http://127.0.0.1:" + str(self.server.server_port)

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.directory.cleanup()

    def request(self, path, body=None, auth=True):
        headers = {"Authorization": "Bearer " + (coordinator.TOKEN if auth else "wrong")}
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(self.url + path, data=data, headers=headers)
        try:
            with urllib.request.urlopen(req, timeout=2) as response:
                return response.status, json.load(response)
        except urllib.error.HTTPError as error:
            return error.code, json.load(error)

    def test_roster_presence_and_rejection(self):
        self.assertEqual(self.request('/state', auth=False)[0], 401)
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0, "2": 0}})[0], 400)
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0, "2": 1}})[0], 200)
        def beat(uid, job, ready=True):
            return self.request('/heartbeat', {"user_id": uid, "place": 123, "job": job, "ready": ready})[0]
        self.assertEqual(beat('3', 'a'), 400)
        self.assertEqual(beat('1', 'a'), 200)
        self.assertFalse(self.request('/state')[1]['all_ready'])
        self.assertEqual(beat('2', 'b'), 200)
        self.assertFalse(self.request('/state')[1]['all_ready'])
        self.assertEqual(beat('2', 'a', False), 200)
        self.assertFalse(self.request('/state')[1]['all_ready'])
        self.assertEqual(beat('2', 'a'), 200)
        self.assertTrue(self.request('/state')[1]['all_ready'])
        self.assertEqual(set(self.request('/state')[1]['presence']), {'1', '2'})
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "debug": {"bot": True, "follow": True, "phase": "follow"}})[0], 200)
        self.assertEqual(self.request('/state')[1]['presence']['1']['debug']['phase'], 'follow')
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "observations": {"2": [1, 2, 3]}})[0], 200)
        self.assertEqual(self.request('/state')[1]['presence']['1']['observations']['2'], [1, 2, 3])
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "observations": {"3": [1, 2, 3]}})[0], 400)
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "observations": {"2": [1, 2]}})[0], 400)
        self.assertGreaterEqual(self.request('/state')[1]['presence']['1']['age'], 0)
        coordinator.presence['1']['at'] -= 21
        self.assertFalse(self.request('/state')[1]['all_ready'])
        self.assertNotIn('1', self.request('/state')[1]['presence'])


if __name__ == '__main__':
    unittest.main()
