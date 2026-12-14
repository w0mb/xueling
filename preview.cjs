const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const {spawn} = require('node:child_process');
const root = path.join(__dirname, 'mobile-service', 'build', 'web');
const types = {'.html':'text/html; charset=utf-8','.js':'application/javascript','.wasm':'application/wasm','.json':'application/json','.png':'image/png'};
const url = 'http://127.0.0.1:18743';
const server = http.createServer((req,res) => {
  let file;
  try {
    const route = decodeURIComponent(new URL(req.url,url).pathname);
    file = path.resolve(root, '.' + (route === '/' ? '/index.html' : route));
    if (!file.startsWith(root + path.sep)) throw Error();
  } catch { res.writeHead(400).end(); return; }
  fs.readFile(file,(err,data) => {
    if (err) {res.writeHead(404).end(); return;}
    res.setHeader('Content-Type',types[path.extname(file)] || 'application/octet-stream');
    if (path.basename(file) === 'flutter_bootstrap.js') data = data.toString().replace('_flutter.loader.load({','_flutter.loader.load({config:{canvasKitBaseUrl:"/canvaskit/"},');
    res.end(data);
  });
});
const open = () => spawn('explorer.exe',[url],{windowsHide:true});
server.on('error', async err => {
  if(err.code === 'EADDRINUSE' && await fetch(url+'/version.json').then(r=>r.json()).then(v=>v.app_name==='xueling').catch(()=>false)) open();
  else {console.error(err.message);process.exitCode=1;}
});
server.listen(18743,'127.0.0.1',()=>{console.log(url);open();});
