import pathlib,json,hashlib,base64,zipfile,io,csv,sys
root=pathlib.Path(sys.argv[1])
d,=root.glob('lib/python*/site-packages/mlia/resources/runtimes/arm/vela/public/any/0.3.1')
fn,=d.glob("*.whl")
with zipfile.ZipFile(fn) as z:
 files={f:z.read(f) for f in z.namelist()}
meta,=[f for f in files if f.endswith('dist-info/METADATA')]
record,=[f for f in files if f.endswith('dist-info/RECORD')]
assert b'ethos-u-vela==5.2.0' in files[meta]
files[meta]=files[meta].replace(b'ethos-u-vela==5.2.0',b'ethos-u-vela==4.4.1')
stream=io.StringIO()
out=csv.writer(stream)
for key,x in files.items():
 if key!=record:out.writerow([key,'sha256='+base64.urlsafe_b64encode(hashlib.sha256(x).digest()).decode().rstrip('='),len(x)])
out.writerow([record,'','']);files[record]=stream.getvalue().encode()
with zipfile.ZipFile(fn,'w',zipfile.ZIP_DEFLATED) as z:
 for f,data in files.items(): z.writestr(f,data)
jp=d/'definition.runtime.json'
j=json.loads(jp.read_text());j['wheels'][0]['sha256']=hashlib.sha256(fn.read_bytes()).hexdigest()
j['label']='Local MLIA test with Vela 4.4.1'
jp.write_text(json.dumps(j,indent=2))
