"""Run against a DISPOSABLE local test server. Creates random test accounts.
RAHA_TEST_URL defaults to http://127.0.0.1:8090; RAHA_REGISTRATION_CODE required.
"""
import json, os, uuid, urllib.request, urllib.error
from concurrent.futures import ThreadPoolExecutor
BASE=os.environ.get('RAHA_TEST_URL','http://127.0.0.1:8090')
CODE=os.environ['RAHA_REGISTRATION_CODE']
def request(path, body=None, token=None, status=200):
    headers={'Content-Type':'application/json'}
    if token: headers['Authorization']='Bearer '+token
    req=urllib.request.Request(BASE+path,data=None if body is None else json.dumps(body).encode(),headers=headers)
    try:
        with urllib.request.urlopen(req,timeout=20) as response: actual=response.status;data=response.read()
    except urllib.error.HTTPError as error: actual=error.code;data=error.read()
    assert actual==status,(path,actual,status,data)
    return json.loads(data)

def account():
    name='test_'+uuid.uuid4().hex[:12]
    result=request('/v1/account/register',{'username':name,'password':'disposable-test-password','registrationCode':CODE})
    return name,result['accountId'],result['token']

def main():
    a,aid,at=account();b,bid,bt=account();_,_,ct=account()
    request('/health',status=401)
    health_a=request('/health',token=at)
    assert health_a['protocolVersion']==3
    assert health_a['syncAccountId']!=request('/health',token=bt)['syncAccountId']
    def change(device,clock,title): return dict(changeId=str(uuid.uuid4()),entityType='home_entry',entityId='same-id',operation='upsert',version=sum(clock.values()),deviceId=device,clock=clock,updatedAtUtc='2026-09-15T10:00:00Z',payload={'id':'same-id','title':title})
    first=change('A',{'A':9},'A title')
    for _ in range(2): assert request('/v1/sync/push',{'deviceId':'A','changes':[first]},at)['accepted']==[first['changeId']]
    assert request('/v1/sync/pull?cursor=0&deviceId=B',token=at)['changes'][0]['payload']['title']=='A title'
    assert request('/v1/sync/pull?cursor=0&deviceId=B',token=bt)['changes']==[]
    selected=request('/v1/sync/pull?cursor=0&deviceId=B&types=rich_note',token=at)
    assert selected['changes']==[] and int(selected['nextCursor'])>0
    assert request('/v1/sync/pull?cursor=0&deviceId=B&types=',token=at)['changes']==[]
    assert len(request('/v1/sync/pull?cursor=0&deviceId=B&types=home_entry',token=at)['changes'])==1
    assert request('/v1/sync/push',{'deviceId':'A','changes':[first]},bt)['accepted']==[first['changeId']]
    conflict=request('/v1/sync/push',{'deviceId':'B','changes':[change('B',{'A':1,'B':1},'B title')]},at)
    assert len(conflict['conflicts'])==1 and conflict['accepted']==[]
    request('/v1/collab/messages',{'id':str(uuid.uuid4()),'to':bid,'text':'not friends'},at,status=403)
    request('/v1/collab/friends',{'username':b,'action':'request'},at)
    request('/v1/collab/friends',{'username':b,'action':'accept'},at,status=403)
    request('/v1/collab/friends',{'username':a,'action':'accept'},bt)
    message={'id':str(uuid.uuid4()),'to':bid,'text':'hello'}
    request('/v1/collab/messages',message,at);request('/v1/collab/messages',message,at)
    assert len(request('/v1/collab/messages?peer='+aid,token=bt)['messages'])==1
    request('/v1/collab/messages',{**message,'text':'different'},at,status=409)
    request('/v1/collab/messages',{'id':message['id'],'to':aid,'text':'reply'},bt)
    sid=request('/v1/collab/shared',{'to':bid,'permission':'read','payload':{'title':'Private'}},at)['id']
    edit={'action':'update','id':sid,'version':1,'payload':{'title':'Changed'}}
    request('/v1/collab/shared',edit,bt,status=403);request('/v1/collab/shared',edit,ct,status=403)
    request('/v1/collab/shared',edit,at);request('/v1/collab/shared',edit,at,status=409)
    request('/v1/collab/friends',{'username':b,'action':'block'},at)
    assert request('/v1/collab/shared',token=bt)['records']==[]
    request('/v1/collab/messages',{'id':str(uuid.uuid4()),'to':aid,'text':'blocked'},bt,status=403)
    def push_large(device):
        item=change(device,{device:1},'large')
        item['entityId']='large-'+device
        item['payload']={'id':item['entityId'], 'data':'x'*(4*1024*1024)}
        assert request('/v1/sync/push',{'deviceId':device,'changes':[item]},ct)['accepted']==[item['changeId']]
        return item['changeId']
    with ThreadPoolExecutor(max_workers=2) as pool:
        expected=set(pool.map(push_large,['d1','d2']))
    page1=request('/v1/sync/pull?cursor=0&deviceId=reader',token=ct)
    assert page1['hasMore'] and len(page1['changes'])==1
    page2=request('/v1/sync/pull?cursor='+page1['nextCursor']+'&deviceId=reader',token=ct)
    assert len(page2['changes'])==1 and not page2['hasMore']
    assert {x['changeId'] for x in page1['changes']+page2['changes']}==expected
    if os.environ.get('RAHA_MAX_SYNC_HISTORY_BYTES')=='10485760':
        small = change('d3', {'d3':1}, 'standalone')
        large = change('d4', {'d4':1}, 'too large')
        large['entityId'] = 'overflow'
        large['payload'] = {'id':'overflow','data':'z'*(3*1024*1024)}
        request('/v1/sync/push',{'deviceId':'d3','changes':[small,large]},ct,status=507)
        assert not request('/v1/sync/pull?cursor='+page2['nextCursor']+'&deviceId=reader',token=ct)['changes']
        print('PASS history quota rolls back an entire push')
    rotated=request('/v1/account/rotate',{},at)['token']
    request('/health',token=at,status=401)
    assert request('/health',token=rotated)['syncAccountId']==health_a['syncAccountId']
    other_session=request('/v1/account/login',{'username':a,'password':'disposable-test-password'},None)['token']
    request('/v1/account/logout-all',{},rotated)
    request('/health',token=rotated,status=401)
    request('/health',token=other_session,status=401)
    assert request('/health',token=bt)['protocolVersion']==3
    password = 'disposable-test-password'
    def login(pw, status=200):
        return request('/v1/account/login',{'username':a,'password':pw},status=status)
    x,y = login(password)['token'], login(password)['token']
    path = '/v1/account/sessions'
    sessions = request(path,token=x)['sessions']
    assert len(sessions)==2 and sum(item['current'] for item in sessions)==1
    assert all(set(item)=={'current','id','expiresAt'} for item in sessions)
    other = next(item['id'] for item in sessions if not item['current'])
    request('/health',token=other,status=401)
    revoke = '/v1/account/revoke-session'
    foreign = request(path,token=bt)['sessions'][0]['id']
    request(revoke,{'sessionId':foreign,'currentPassword':password},x,status=404)
    request(revoke,{'sessionId':other,'currentPassword':'wrong'},x,status=403)
    request('/health',token=y)
    request(revoke,{'sessionId':other,'currentPassword':password},x)
    request('/health',token=y,status=401)
    assert len(request(path,token=x)['sessions'])==1
    new_password = 'new-disposable-password'
    update = '/v1/account/change-password'
    request(update,{'currentPassword':'wrong','newPassword':new_password},x,status=403)
    request(update,{'currentPassword':password,'newPassword':new_password},x)
    request('/health',token=x,status=401)
    login(password,401)
    assert login(new_password)['accountId']==aid
    request('/health',token=bt)
    print('PASS session listing, cross-account isolation, revocation and password change')
    print('PASS parallel pushes, byte-bounded pull, stable account identity, selective pull, account isolation, exact retry ACK, causal conflict, friendship, message deduplication, share permissions, CAS, revocation, session rotation, logout-all')
if __name__=='__main__':main()
