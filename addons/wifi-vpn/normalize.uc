// Functions scope() and profile() from rpc.uc are prepended at build time.
import { stdin } from 'fs';
let s=scope();
if (ARGV[0]=='scope'){ print(sprintf('%J',s));exit(0); }
let data=json(stdin.read('all'));
if (s.result!='ok'||s.ssid!==data.ssid)exit(1);
let text=profile(data.config);
if(text==null)exit(1);
print(text);
