"""Validate the complete compiled catalog and, optionally, the copy inside the APK."""
from pathlib import Path
from zipfile import ZipFile
import hashlib, sqlite3, zlib, struct, base64, json, sys
ROOT = Path(__file__).resolve().parents[1]
def check(apk=None):
    data=(ROOT/'catalog/remotes.db').read_bytes()
    digest=(ROOT/'catalog/digest').read_text(encoding='ascii')
    assert hashlib.sha256(data).hexdigest()==digest
    if apk:
        with ZipFile(apk) as z:
            for name in ['remotes.db','digest','notices.md']:
                assert z.read('assets/flutter_assets/catalog/'+name)==(ROOT/'catalog'/name).read_bytes()
            assert all(not n.lower().endswith(('.xbackup','.xremote','.dpapi','.keystore','.jks')) for n in z.namelist())
    db=sqlite3.connect(':memory:')
    db.deserialize(data)
    assert db.execute('pragma integrity_check').fetchone()==('ok',)
    assert db.execute('pragma user_version').fetchone()==(1,)
    rows=0
    total=0
    details=0
    for id,kind,count,text in db.execute('select id,kind,qty,labels from profile join keys using(id)'):
        labels=json.loads(text)
        assert len(labels)==count and len(text.encode())<1200000
        assert len({name.casefold() for name,hz in labels})==count
        assert all(0<len(name.encode('utf-16-le'))<=120 for name,hz in labels)
        groups=db.execute('select part,content from block where id=? order by part',(id,)).fetchall()
        if kind!='ir':
            assert kind in ('profile','reference') and not groups and 0<count<=50
            assert all(hz==0 for name,hz in labels)
            details+=1
            continue
        assert count>0 and len(groups)==(count+47)//48
        rows+=1
        for i,(part,b) in enumerate(groups):
            assert i==part and len(b)<1200000
            texts=json.loads(zlib.decompress(b))
            assert len(texts)==min(count-48*i,48)
            for j,code in enumerate(texts):
                raw=base64.b64decode(code,validate=True)
                assert 12<=len(raw)<=8192 and len(raw)%2==0
                intervals=struct.unpack('<%dH'%(len(raw)//2),raw)
                assert min(intervals)>=20 and sum(intervals)<2000000
                assert 20000<=labels[i*48+j][1]<=60000
                total+=1
    assert db.execute("select count(*) from profile").fetchone()[0]==rows+details
    print('OK',rows,'IR profiles,',total,'buttons,',details,'RF templates. SHA256',digest)
if __name__=='__main__':
    if not __debug__:raise ValueError('Run with assertions enabled')
    check(sys.argv[1] if len(sys.argv)>1 else None)

