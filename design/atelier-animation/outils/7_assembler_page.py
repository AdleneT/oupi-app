import os, sys
import json
s=open(os.path.join(os.path.dirname(__file__), 'page.html')).read()
rig=json.load(open(sys.argv[1] + '/rig.json')); park=json.load(open(sys.argv[2] + '/park.json'))
out=s.replace('__RIG__',json.dumps(rig,separators=(',',':'))).replace('__PARK__',json.dumps(park,separators=(',',':')))
open(os.path.join(os.path.dirname(__file__), '..', 'index.html'),'w').write(out)
