import importlib.util
from concurrent.futures import ThreadPoolExecutor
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
        coordinator.EXTENSION_ZIP = Path(self.directory.name) / "private-server-sync.zip"
        coordinator.EXTENSION_ZIP.write_bytes(b"PK\x03\x04test archive")
        coordinator.TOKEN = "test-token-123456789"
        coordinator.roster = {"leader": None, "members": {}}
        coordinator.presence.clear()
        coordinator.private_lists.clear()
        coordinator.logs.clear()
        coordinator.log_seq = 0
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
        self.assertTrue(self.request('/state')[1]['all_present'])
        self.assertEqual(beat('2', 'a', False), 200)
        self.assertFalse(self.request('/state')[1]['all_ready'])
        self.assertFalse(self.request('/state')[1]['all_present'])
        self.assertEqual(beat('2', 'a'), 200)
        self.assertTrue(self.request('/state')[1]['all_ready'])
        self.assertEqual(set(self.request('/state')[1]['presence']), {'1', '2'})
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "debug": {"bot": True, "follow": True, "phase": "follow"}})[0], 200)
        self.assertEqual(self.request('/state')[1]['presence']['1']['debug']['phase'], 'follow')
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "debug": {"bot": True, "follow": True, "phase": "follow", "inDungeon": True}})[0], 200)
        self.assertTrue(self.request('/state')[1]['presence']['1']['debug']['inDungeon'])
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "debug": {"bot": True, "follow": True, "phase": "follow", "inDungeon": "yes"}})[0], 400)
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "observations": {"2": [1, 2, 3]}})[0], 200)
        self.assertEqual(self.request('/state')[1]['presence']['1']['observations']['2'], [1, 2, 3])
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "observations": {"3": [1, 2, 3]}})[0], 400)
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": "a", "ready": True, "observations": {"2": [1, 2]}})[0], 400)
        self.assertGreaterEqual(self.request('/state')[1]['presence']['1']['age'], 0)
        coordinator.presence['1']['at'] -= 21
        self.assertFalse(self.request('/state')[1]['all_ready'])
        self.assertFalse(self.request('/state')[1]['all_present'])
        self.assertNotIn('1', self.request('/state')[1]['presence'])

    def test_leader_heartbeat_carries_join_target(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0, "2": 1}})[0], 200)
        base = {"place": 123, "job": "cur", "ready": True}
        tgt = {"place": 123, "job": "target-job"}
        self.assertEqual(self.request('/heartbeat', {**base, "user_id": "2", "target": tgt})[0], 400)
        self.assertEqual(self.request('/heartbeat', {**base, "user_id": "1", "target": {"place": 0, "job": "x"}})[0], 400)
        self.assertEqual(self.request('/heartbeat', {**base, "user_id": "1", "target": tgt})[0], 200)
        self.assertEqual(self.request('/state')[1]['leader_location']['target'], tgt)
        self.assertEqual(self.request('/heartbeat', {**base, "user_id": "1"})[0], 200)
        self.assertIsNone(self.request('/state')[1]['leader_location']['target'])

    def test_private_server_intersection_requires_complete_fresh_roster(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0, "2": 1}})[0], 200)
        def submit(uid, servers, complete=True, place=123):
            return self.request('/private-servers', {"user_id": uid, "place": place, "complete": complete, "servers": servers})
        def server(sid, name): return {"id": sid, "name": name}
        self.assertEqual(submit('1', [server('10', 'shared')], False)[0], 400)
        self.assertEqual(submit('3', [server('10', 'shared')])[0], 400)
        self.assertEqual(submit('1', [{"id": "10", "name": "x", "accessCode": "never"}])[0], 400)
        self.assertEqual(submit('1', [server('10', 'shared'), server('20', 'one')])[0], 200)
        status = self.request('/private-servers?place=123')[1]
        self.assertFalse(status['complete'])
        self.assertEqual(status['servers'], [])
        self.assertEqual(submit('2', [server('10', 'shared'), server('30', 'two')], place=999)[0], 200)
        self.assertFalse(self.request('/private-servers?place=123')[1]['complete'])
        self.assertEqual(submit('2', [server('10', 'shared'), server('30', 'two')])[0], 200)
        status = self.request('/private-servers?place=123')[1]
        self.assertTrue(status['complete'])
        self.assertEqual(status['servers'], [{"id": "10", "name": "shared", "owner_id": None, "team_owned": False, "owner_conflict": False, "job_id": None, "job_conflict": False, "playing": None, "team_live": False}])
        self.assertEqual(status['preferred_id'], '10')
        self.assertEqual(self.request('/private-servers/invalidate', {"user_id": "3", "place": 123})[0], 400)
        self.assertEqual(self.request('/private-servers/invalidate', {"user_id": "2", "place": 123})[0], 200)
        self.assertFalse(self.request('/private-servers?place=123')[1]['complete'])
        self.assertEqual(submit('2', [server('10', 'shared')])[0], 200)
        coordinator.private_lists[(123, '2')]['at'] -= coordinator.PRIVATE_LIST_TTL + 1
        self.assertFalse(self.request('/private-servers?place=123')[1]['complete'])
        self.assertEqual(submit('2', [server('10', 'shared'), server('10', 'dup')])[0], 400)
        self.assertEqual(self.request('/private-servers?place=123', auth=False)[0], 401)

    def test_private_server_preference_uses_owner_ids_and_rejects_conflicts(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0, "2": 1}})[0], 200)
        def submit(uid, servers):
            return self.request('/private-servers', {"user_id": uid, "place": 123, "complete": True, "servers": servers})
        self.assertEqual(submit('1', [
            {"id": "10", "name": "other", "owner_id": "9"},
            {"id": "20", "name": "team", "owner_id": "2"},
            {"id": "30", "name": "conflict", "owner_id": "1"},
        ])[0], 200)
        self.assertEqual(submit('2', [
            {"id": "10", "name": "other"},
            {"id": "20", "name": "team"},
            {"id": "30", "name": "conflict", "owner_id": "9"},
        ])[0], 200)
        result = self.request('/private-servers?place=123')[1]
        self.assertEqual(result['preferred_id'], '20')
        self.assertEqual([row['id'] for row in result['servers']], ['20', '10', '30'])
        self.assertTrue(result['servers'][0]['team_owned'])
        self.assertTrue(result['servers'][2]['owner_conflict'])
        self.assertIsNone(result['servers'][2]['owner_id'])
        self.assertEqual(submit('1', [{"id": "10", "name": "x", "owner_id": "abc"}])[0], 400)

    def test_empty_shared_server_preferred_but_team_live_server_kept(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0, "2": 1}})[0], 200)
        def submit(uid, servers):
            return self.request('/private-servers', {"user_id": uid, "place": 123, "complete": True, "servers": servers})
        a = '11111111-1111-4111-8111-111111111111'
        b = '22222222-2222-4222-8222-222222222222'
        rows = [
            {"id": "10", "name": "busy mutual", "owner_id": "2", "job_id": a, "playing": 3},
            {"id": "20", "name": "empty", "owner_id": "9", "job_id": b, "playing": 0},
        ]
        self.assertEqual(submit('1', rows)[0], 200)
        self.assertEqual(submit('2', rows)[0], 200)
        result = self.request('/private-servers?place=123')[1]
        self.assertEqual([row['id'] for row in result['servers']], ['20', '10'])
        self.assertEqual(result['servers'][0]['playing'], 0)
        self.assertEqual(result['preferred_id'], '20')
        # A roster member live inside a server keeps the team there instead of splitting.
        self.assertEqual(self.request('/heartbeat', {"user_id": "1", "place": 123, "job": a, "ready": True})[0], 200)
        result = self.request('/private-servers?place=123')[1]
        self.assertEqual([row['id'] for row in result['servers']], ['10', '20'])
        self.assertTrue(result['servers'][0]['team_live'])
        self.assertEqual(result['preferred_id'], '10')
        # Invalid counts are rejected; the highest snapshot count wins.
        self.assertEqual(submit('2', [{"id": "20", "name": "empty", "owner_id": "9", "job_id": b, "playing": -1}])[0], 400)
        self.assertEqual(submit('2', [{"id": "20", "name": "empty", "owner_id": "9", "job_id": b, "playing": "many"}])[0], 400)
        self.assertEqual(submit('2', [{"id": "20", "name": "empty", "owner_id": "9", "job_id": b, "playing": 0}])[0], 200)
        self.assertEqual(submit('1', [
            {"id": "20", "name": "empty", "owner_id": "9", "job_id": b, "playing": 2},
            {"id": "10", "name": "busy mutual", "owner_id": "2", "job_id": a, "playing": 3},
        ])[0], 200)
        by_id = {row['id']: row for row in self.request('/private-servers?place=123')[1]['servers']}
        self.assertEqual(by_id['20']['playing'], 2)

    def test_running_shared_server_can_be_kept_open_by_non_roster_player(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0}})[0], 200)
        rows = [
            {"id": "10", "name": "idle team", "owner_id": "1"},
            {"id": "20", "name": "keeper", "owner_id": "99", "job_id": "11111111-1111-4111-8111-111111111111"},
        ]
        self.assertEqual(self.request('/private-servers', {"user_id": "1", "place": 123, "complete": True, "servers": rows})[0], 200)
        result = self.request('/private-servers?place=123')[1]
        self.assertEqual(result['preferred_id'], '20')
        self.assertEqual(result['servers'][0]['name'], 'keeper')
        self.assertFalse(result['servers'][0]['team_owned'])

    def test_private_server_instance_requires_valid_nonconflicting_job_id(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0, "2": 1}})[0], 200)
        def submit(uid, row):
            return self.request('/private-servers', {"user_id": uid, "place": 123, "complete": True, "servers": [row]})
        a = '11111111-1111-4111-8111-111111111111'
        b = '22222222-2222-4222-8222-222222222222'
        self.assertEqual(submit('1', {"id":"20", "name":"A", "owner_id":"1", "job_id":a})[0], 200)
        self.assertEqual(submit('2', {"id":"20", "name":"A"})[0], 200)
        self.assertEqual(self.request('/private-servers?place=123')[1]['servers'][0]['job_id'], a)
        self.assertEqual(submit('2', {"id":"20", "name":"A", "job_id":b})[0], 200)
        row = self.request('/private-servers?place=123')[1]['servers'][0]
        self.assertTrue(row['job_conflict'])
        self.assertIsNone(row['job_id'])
        self.assertEqual(submit('2', {"id":"20", "name":"A", "job_id":"not-a-uuid"})[0], 400)
        self.assertEqual(submit('2', {"id":"20", "name":"A", "job_id":"00000000-0000-0000-0000-000000000000"})[0], 400)
        self.assertEqual(submit('2', {"id":"20", "name":"A", "accessCode":"secret"})[0], 400)

    def test_join_adds_free_index_preserving_leader_and_is_idempotent(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0, "2": 2}})[0], 200)
        self.assertEqual(self.request('/roster/join', {"user_id": "3"})[0], 200)
        saved = self.request('/state')[1]['roster']
        self.assertEqual(saved, {"leader": "1", "members": {"1": 0, "2": 2, "3": 1}})
        self.assertEqual(self.request('/roster/join', {"user_id": "3"})[0], 200)
        self.assertEqual(self.request('/state')[1]['roster'], saved)
        self.assertEqual(self.request('/roster/join', {"user_id": "bad"})[0], 400)
        self.assertEqual(self.request('/roster/join', {"user_id": "4"}, auth=False)[0], 401)
        self.assertEqual(self.request('/state')[1]['roster'], saved)

    def test_join_initial_roster_and_full_roster(self):
        self.assertEqual(self.request('/roster/join', {"user_id": "9"})[0], 200)
        self.assertEqual(self.request('/state')[1]['roster'], {"leader": "9", "members": {"9": 0}})
        full = {str(i + 1): i for i in range(30)}
        self.assertEqual(self.request('/roster', {"leader": "1", "members": full})[0], 200)
        self.assertEqual(self.request('/roster/join', {"user_id": "31"})[0], 400)
        self.assertEqual(self.request('/state')[1]['roster']['members'], full)

    def test_simultaneous_joins_receive_distinct_indices(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0}})[0], 200)
        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [pool.submit(self.request, '/roster/join', {"user_id": uid}) for uid in ('2', '3')]
            self.assertTrue(all(f.result()[0] == 200 for f in futures))
        saved = self.request('/state')[1]['roster']
        self.assertEqual(saved['leader'], '1')
        self.assertEqual(set(saved['members'].values()), {0, 1, 2})
        self.assertEqual(json.loads(coordinator.STATE_FILE.read_text(encoding='utf-8')), saved)

    def test_bot_logs_are_stored_and_readable_since(self):
        self.assertEqual(self.request('/roster', {"leader": "1", "members": {"1": 0}})[0], 200)
        self.assertEqual(self.request('/log', {"user_id": "2", "tag": "boot", "text": "hi"})[0], 400)
        self.assertEqual(self.request('/log', {"user_id": "1", "tag": "", "text": "hi"})[0], 400)
        self.assertEqual(self.request('/log', {"user_id": "1", "tag": "boot", "text": ""})[0], 400)
        self.assertEqual(self.request('/log', {"user_id": "1", "tag": "boot", "text": "x" * 8001})[0], 400)
        self.assertEqual(self.request('/log', {"user_id": "1", "tag": "boot", "text": "v1"})[0], 200)
        self.assertEqual(self.request('/log', {"user_id": "1", "tag": "orbit", "text": "v2"})[0], 200)
        status, body = self.request('/logs')
        self.assertEqual(status, 200)
        self.assertEqual([entry["text"] for entry in body["logs"]], ["v1", "v2"])
        self.assertEqual(body["latest"], 2)
        self.assertEqual(body["logs"][0]["tag"], "boot")
        status, body = self.request('/logs?since=1')
        self.assertEqual([entry["text"] for entry in body["logs"]], ["v2"])
        self.assertEqual(self.request('/logs?since=x')[0], 400)
        self.assertEqual(self.request('/logs', auth=False)[0], 401)

    def test_only_extension_download_is_public(self):
        with urllib.request.urlopen(self.url + '/downloads/private-server-sync.zip', timeout=2) as response:
            self.assertEqual(response.status, 200)
            self.assertEqual(response.headers['Content-Type'], 'application/zip')
            self.assertEqual(response.read(), b'PK\x03\x04test archive')
        self.assertEqual(self.request('/state', auth=False)[0], 401)
        self.assertEqual(self.request('/downloads/../team-key.txt', auth=False)[0], 401)
        coordinator.EXTENSION_ZIP.unlink()
        self.assertEqual(self.request('/downloads/private-server-sync.zip', auth=False)[0], 404)


if __name__ == '__main__':
    unittest.main()
