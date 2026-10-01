import asyncio, json, ssl, websockets, itertools
URL = 'wss://red.derivws.com/websockets/v3?app_id=1089'
CTX = ssl.create_default_context(cafile='/root/.ccr/ca-bundle.crt')
class D:
    def __init__(self): self.ids = itertools.count(1); self.wait = {}; self.subs = {}
    async def open(self):
        self.ws = await websockets.connect(URL, ssl=CTX, open_timeout=20, max_size=2**24, ping_interval=20)
        self.reader = asyncio.create_task(self._read()); return self
    async def _read(self):
        async for raw in self.ws:
            m = json.loads(raw); rid = m.get('req_id')
            sub = (m.get('subscription') or {}).get('id')
            if rid in self.wait and not self.wait[rid].done(): self.wait.pop(rid).set_result(m)
            elif rid in self.subs: await self.subs[rid].put(m)
    async def ask(self, req, timeout=30):
        rid = next(self.ids); f = asyncio.get_running_loop().create_future(); self.wait[rid] = f
        await self.ws.send(json.dumps({**req, 'req_id': rid}))
        return await asyncio.wait_for(f, timeout)
    async def subscribe(self, req):
        rid = next(self.ids); q = asyncio.Queue(); self.subs[rid] = q
        await self.ws.send(json.dumps({**req, 'subscribe': 1, 'req_id': rid})); return q
