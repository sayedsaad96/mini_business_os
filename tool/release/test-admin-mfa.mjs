import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const html = readFileSync('supabase/admin/index.html', 'utf8');
const qr = readFileSync('supabase/admin/qrcode.js', 'utf8');
const id = '11111111-1111-4111-8111-111111111111';
for (const enrolled of [false, true]) {
  const nodes = {};
  for (const [, name] of html.matchAll(/\bid="([^"]+)"/g)) {
    const classes = new Set();
    nodes[name] = {
      style: {}, value: '', classList: {add: c=>classes.add(c), remove:c=>classes.delete(c)},
      addEventListener(event, handler) { this[event] = handler; },
      removeAttribute(attr) { delete this[attr]; },
    };
  }
  let verified = false;
  const paths = [];
  const context = vm.createContext({
    document: {getElementById: n=>nodes[n],querySelectorAll:()=>[]},
    window: {}, localStorage:{getItem:()=>null}, sessionStorage:{getItem:()=>null, setItem(){}},
    async fetch(path, options) {
      path = path.replace('https://test.invalid','');
      paths.push(path);
      let body = {}, ok = true;
      if (path==='/admin/me') {
        ok = verified;
        body = ok ? {data:{aal:'aal2'}} : {error:'step-up MFA (aal2) is required'};
      } else if (path==='/auth/v1/user') {
        assert.equal(options.method,'GET');
        body={factors:enrolled?[{factor_type:'totp',status:'verified',id}]:[]};
      } else if (path==='/auth/v1/factors') {
        body={id,totp:{uri:'otpauth://totp/test?secret=DEMO'}};
      } else if (path==='/auth/v1/factors/'+id+'/challenge') {
        body={id:'test'};
      } else if (path==='/auth/v1/factors/'+id+'/verify') {
        assert.equal(JSON.parse(options.body).code,'123456');
        verified=true;
        body={access_token:'test'};
      } else if (path.startsWith('/admin/kpis')) body={data:{}};
      else throw Error('Unexpected request');
      return {ok,json:async()=>body};
    },
  });
  vm.runInContext(qr,context);
  vm.runInContext(html.split('<script>')[1].split('</script>')[0],context);
  nodes.gatewayUrl.value='https://test.invalid';
  await vm.runInContext("session={access_token:'test'};resumeOperator()",context);
  assert.equal(nodes.verifyMfaBtn.disabled,true);
  if (!enrolled) {
    nodes.mfaCode.value='123456';
    await nodes.verifyMfaBtn.click();
    assert.equal(paths.length,2);
    nodes.mfaCode.value='';
    await nodes.enrollMfaBtn.click();
    assert.match(nodes.mfaQr.src,/^data:image/);
    assert.equal(nodes.mfaQr.hidden,false);
  }
  nodes.mfaCode.value='١٢٣٤٥٦';
  nodes.mfaCode.input();
  assert.equal(nodes.verifyMfaBtn.disabled,false);
  await nodes.verifyMfaBtn.click();
  assert(verified);
  assert.equal(nodes.mfaQr.hidden,true);
  assert.equal(nodes.mfaQr.src,undefined);
  assert(paths.at(-1).startsWith('/admin/kpis'));
  console.log(enrolled?'PASS existing TOTP':'PASS first TOTP setup');
}
