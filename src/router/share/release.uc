// Accept only matching stable release assets of a known type and architecture.
import { readfile } from 'fs';
let j=json(readfile(ARGV[0])), typ=ARGV[1], v=replace(j.tag_name || '',/^v/,'');
if(!match(v,/^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,4}$/)|| j.draft || j.prerelease) exit(1);
let names={flow:'zapret-discord-youtube-'+v+'.tar.gz',zap:'zapret2-v'+v+'-openwrt-embedded.tar.gz',tach:'tachyon-core-'+ARGV[2]+'-v'+v+'_light.tar.gz'};
let n=names[typ];
for(let item in j.assets) {
 if (item.name!=n || item.size<10000 || item.size>12582912 || !match(item.digest || '',/^sha256:[0-9a-f]{64}$/)) continue;
 print(v+' '+n+' '+substr(item.digest,7)+' '+item.size+'\n');
 exit(0);
}
exit(1);
