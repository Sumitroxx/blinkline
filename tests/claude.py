#!/usr/bin/env python3
# A pretend Claude for flow tests: speaks the same stream-json as the real one, but answers from a script.
import json,os,sys,threading,queue,time
scene=json.load(open(os.environ['BLINKLINE_FLOW']))[int(os.environ['BLINKLINE_SCENE'])]; rules=scene.get('brain',[]); used=os.environ['BLINKLINE_FLOW']+'.used'+os.environ['BLINKLINE_SCENE']
lock=threading.Lock(); inbox=queue.Queue(); replies={}; cut=threading.Event(); n=0
def out(o):
    with lock: sys.stdout.write(json.dumps(o)+'\n'); sys.stdout.flush()
def ev(e): out({'type':'stream_event','event':e})
def reader():
    for l in sys.stdin:
        try: o=json.loads(l)
        except: continue
        if o.get('type')=='user': inbox.put(''.join(c.get('text','') for c in o['message']['content']))
        elif o.get('type')=='control_request' and o['request'].get('subtype')=='interrupt': cut.set()
        elif o.get('type')=='control_response': r=o['response']; replies.setdefault(r['request_id'],queue.Queue()).put(r)
    os._exit(0)
def pause(s):
    t=time.time()
    while time.time()-t<s:
        if cut.is_set(): return False
        time.sleep(0.01)
    return not cut.is_set()
def call(name,args):
    global n; n+=1; i=f'call{os.getpid()}-{n}'; replies[i]=queue.Queue()
    out({'type':'control_request','request_id':i,'request':{'subtype':'mcp_message','server_name':'mac','message':{'jsonrpc':'2.0','id':n,'method':'tools/call','params':{'name':name,'arguments':args}}}})
    while True:
        try: return replies[i].get(timeout=0.02)
        except queue.Empty:
            if cut.is_set(): return None
def result(t,ok=True): out({'type':'result','subtype':'success' if ok else 'error_during_execution','is_error':not ok,'result':t,'usage':{},'total_cost_usd':0})
def answer(text):
    done=set(open(used).read().split()) if os.path.exists(used) else set(); low=text.split('<screen>')[0].lower(); r=None
    for k,x in enumerate(rules):
        if x.get('once') and str(k) in done: continue
        if all(w.lower() in low for w in ([x['if']] if isinstance(x.get('if',''),str) else x['if'])) and not any(w.lower() in low for w in x.get('not',[])): r=x; open(used,'a').write(f'{k} '); break
    r=r or {'say':'(no rule for this)'}; print('RULE',json.dumps(r)[:120],file=sys.stderr)
    if r.get('mute'): pause(60); return
    if not pause(r.get('wait',0.5)): return
    if r.get('broken'): result('API error: overloaded',False); return True
    ev({'type':'message_start','message':{}})
    if 'do' in r:
        a={'steps':r['do']}; 
        if 'final' in r: a['final']=r['final']
        s=json.dumps(a); ev({'type':'content_block_start','index':0,'content_block':{'type':'tool_use','name':'mcp__mac__do'}})
        for i in range(0,len(s),14):
            ev({'type':'content_block_delta','index':0,'delta':{'type':'input_json_delta','partial_json':s[i:i+14]}})
            if not pause(0.012): return
            if r.get('die') and i>len(s)*0.6: os._exit(3)
        if r.get('fail'): result('API error',False); return
        x=call('do',a)
        if x is None: return
        if not pause(0.25): return
        ev({'type':'message_start','message':{}}); t=r.get('then','-')
    else: t=r.get('say','Done')
    ev({'type':'content_block_start','index':0,'content_block':{'type':'text'}})
    for i in range(0,len(t),6):
        ev({'type':'content_block_delta','index':0,'delta':{'type':'text_delta','text':t[i:i+6]}})
        if not pause(0.01): return
    result(t); return True
threading.Thread(target=reader,daemon=True).start()
while True:
    t=inbox.get(); cut.clear()
    if 'only tests the connection' in t: ev({'type':'message_start','message':{}}); result('ok'); continue
    open(os.environ['BLINKLINE_FLOW']+'.asked','a').write(json.dumps([int(os.environ['BLINKLINE_SCENE']),t.split('<screen>')[0].strip()])+'\n')
    if not answer(t) and cut.is_set(): result('',False)
