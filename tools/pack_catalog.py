"""Build the independent, read-only X04G catalog from public profiles only.
Run with Python 3.11+ in the app directory. No network, private files or credentials.
"""
import argparse, base64, hashlib, json, sqlite3, struct, zlib
from collections import Counter
from pathlib import Path
from zipfile import ZipFile

def compact(value):
    return json.dumps(value, ensure_ascii=False, separators=(',',':'))

def validate(button):
    data=base64.b64decode(button['code'],validate=True)
    assert 12 <= len(data) <= 8192 and not len(data)%2
    us=struct.unpack('<%dH'%(len(data)//2),data)
    assert min(us)>=20 and sum(us)<2000000
    assert type(button['hz']) is int and 20000<=button['hz']<=60000

def txt(s,limit):
    return ' '.join(str(s).split()).encode('utf-16-le')[:limit*2].decode('utf-16-le','ignore').strip()

def pack(db,root,irpaths):
    db.executescript('''
    PRAGMA page_size=4096;
    CREATE TABLE profile(id INTEGER PRIMARY KEY,kind TEXT NOT NULL,brand TEXT NOT NULL,
      model TEXT NOT NULL,category TEXT NOT NULL,origin TEXT NOT NULL,qty INTEGER NOT NULL,
      ref TEXT NOT NULL);
    CREATE TABLE keys(id INTEGER PRIMARY KEY,labels TEXT NOT NULL);
    CREATE TABLE block(id INTEGER,part INTEGER,content BLOB NOT NULL,PRIMARY KEY(id,part)) WITHOUT ROWID;
    PRAGMA user_version=1;
    ''')
    stats=Counter()
    seen=set()
    def insert(row):
        kind=row.get('kind','ir')
        labels=[]
        codes=[]
        names=set()
        if kind=='ir':
            for b in row['buttons']:
                validate(b)
                n=txt(b['name'],60)
                if not n: continue
                name=n
                i=2
                while name.casefold() in names:
                    name=txt(n,53)+' '+str(i)
                    i+=1
                names.add(name.casefold())
                labels.append([name,b['hz']])
                codes.append(b['code'])
            if not labels:return
        else:
            assert kind in ('profile','reference') and 0<len(row['slots'])<=50 and 'buttons' not in row
            labels=[[n,0] for n in row['slots']]
            assert len(set(row['slots']))==len(labels) and all(0<len(n)<=60 for n in row['slots'])
        brand=txt(row['brand'],100) or 'Marca sin identificar'
        model=txt(row['model'],4096) or 'Modelo sin especificar'
        key=(kind,brand.casefold(),model.casefold(),row['category'],hashlib.sha256(compact([labels,codes]).encode()).digest())
        if key in seen:return
        seen.add(key)
        p=db.execute('insert into profile values (NULL,?,?,?,?,?,?,?)',
          (kind,brand,model,row['category'],row['origin'],len(labels),row['ref'])).lastrowid
        db.execute('insert into keys values (?,?)',(p,compact(labels)))
        for start in range(0,len(codes),48):
            payload=zlib.compress(compact(codes[start:start+48]).encode(),6)
            db.execute('insert into block values(?,?,?)',(p,start//48,payload))
        stats[row['origin']+' '+kind]+=1
    for r in json.loads((root/'tools/rf_models.json').read_text(encoding='utf8')): insert(r)
    for path in irpaths:
        with path.open(encoding='utf-8-sig') as src:
            for line in src:
                if line.strip(): insert(json.loads(line))
    db.commit()
    db.execute("vacuum")
    assert db.execute("pragma integrity_check").fetchone()==('ok',)
    assert db.execute("select count(*) from profile where kind!='ir'").fetchone()[0]==53
    assert db.execute("select max(length(cast(labels as blob))) from keys").fetchone()[0]<1200000
    print('Profiles',stats)
    print('IR',db.execute("select count(*),sum(qty),max(qty) from profile where kind='ir'").fetchone())
    print('Categories',db.execute("select category,count(*) from profile where kind='ir' group by category").fetchall())

def licenses(folder):
    sources=[
      ('openinfrared.zip','OpenInfrared','OpenInfrared','https://github.com/openinfrared/database','database-main/LICENSE.txt','GPL-2.0'),
      ('smartHomeHub.zip','SmartIR','Vassilis Panos y colaboradores','https://github.com/smartHomeHub/SmartIR','SmartIR-master/LICENSE','MIT'),
      ('Lucaslhm.zip','Flipper-IRDB','Colaboradores de Flipper-IRDB','https://github.com/Lucaslhm/Flipper-IRDB','Flipper-IRDB-main/LICENSE','CC0-1.0')]
    text=['Catálogo local de X04G Remote 0.5\n\nLos perfiles IR se convirtieron a pulsos y se tradujeron nombres de teclas. Las plantillas RF indican funciones sugeridas para aprender con tu propio mando. Las fichas de referencia no implican compatibilidad con el L20.\n\nReferencias RF\nhttps://rfxcom.com/en/compatibiliteit\nhttps://rflink.nl/devlist.php\n\nLas aportaciones de Flipper-IRDB se limitan a ficheros nuevos posteriores a 2319685. El paquete de fuentes incluye materiales originales, avisos y herramientas de conversión.']
    for fn,name,author,url,file,license in sources:
        with ZipFile(folder/fn) as z:
            text.append(f'{name} · {license}\n{author}\n{url}/tree/{z.comment.decode()}\n\n'+z.read(file).decode('utf-8-sig'))
    return '\n\n—————\n\n'.join(text)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('inputs',nargs='+',type=Path)
    parser.add_argument('--upstream',type=Path,default=Path('../catalog-size'))
    args=parser.parse_args()
    root=Path(__file__).resolve().parents[1]
    assets=root/'catalog'
    assets.mkdir(exist_ok=True)
    db=sqlite3.connect(':memory:')
    pack(db,root,args.inputs)
    data=db.serialize()
    (assets/'remotes.db').write_bytes(data)
    (assets/'digest').write_text(hashlib.sha256(data).hexdigest(),encoding='ascii')
    (assets/'notices.md').write_text(licenses(args.upstream),encoding='utf8')
    print('Database bytes',len(data))


