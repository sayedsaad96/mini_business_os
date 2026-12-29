// Serve a time-limited local onboarding page on the project's Auth redirect
// origin. The browser sends credentials directly to Supabase over HTTPS.
import {createServer} from 'node:http';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';

const panel = readFileSync(new URL('../../build/linked-delivery/MiniBusiness-Admin.html', import.meta.url),'utf8');
const settings = JSON.parse(panel.match(/window\.MBOS_DEPLOYMENT=(\{[^<]*?\});/)[1]);
assert.match(settings.url, /^https:\/\/[a-z0-9]+\.supabase\.co$/);
assert.match(settings.publishableKey, /^sb_publishable_[A-Za-z0-9_-]+$/);
const address = process.argv[2]?.trim().toLowerCase();
assert(address && /^[a-z0-9._+-]+@[a-z0-9.-]+$/.test(address));
const page = `<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>تفعيل حساب الإدارة | Mini Business OS</title>
<style>
body{background:#0f1419;color:#f4f6f8;font:17px/1.8 "Segoe UI",sans-serif;margin:0}
main{max-width:480px;margin:10vh auto;padding:32px;background:#171f27;border:1px solid #39444e;border-radius:16px}
small,a{color:#ffc35c} h1{font-size:26px} input,button{display:block;box-sizing:border-box;width:100%;padding:12px;border-radius:8px;font:inherit;margin:6px 0 16px}
input{background:#101820;border:1px solid #70818f;color:white}button{background:#ffc35c;border:0;cursor:pointer}button:disabled{opacity:.55}
</style><main><small>Mini Business OS</small><h1>تفعيل حساب الإدارة</h1>
<p id="status" role="status">افتح رابط التفعيل من بريدك على هذا الكمبيوتر.</p>
<form hidden id="setup"><label>كلمة مرور جديدة من 12 حرفًا على الأقل
<input type="password" dir="ltr" autocomplete="new-password" required minlength="12" id="password"></label>
<label>تأكيد كلمة المرور<input type="password" dir="ltr" autocomplete="new-password" required minlength="12" id="repeat"></label>
<button id="save">حفظ كلمة المرور</button></form>
<a href="/admin">فتح لوحة الإدارة</a></main>
<script>
const settings=${JSON.stringify(settings)};
const expected=${JSON.stringify(address)};
const params = new URLSearchParams(location.hash.slice(1));
history.replaceState(null,'','/');
const statusBox=document.getElementById('status'),form=document.getElementById('setup');
let token=params.get('access_token');
params.delete('access_token'); params.delete('refresh_token');
async function authUser(method,body) {
  const response=await fetch(settings.url+'/auth/v1/user',{
    method,headers:{'Content-Type':'application/json',apikey:settings.publishableKey,Authorization:'Bearer '+token},
    body:body?JSON.stringify(body):undefined,cache:'no-store',redirect:'error'
  });
  if(!response.ok) throw new Error();
  const user=await response.json();
  if(!user.email_confirmed_at || user.email.toLowerCase()!==expected)throw new Error();
}
if(params.has('error')) statusBox.textContent='الرابط غير صالح أو انتهت صلاحيته. اطلب رابطًا جديدًا.';
if(token) {
  statusBox.textContent='جارٍ التحقق من الحساب…';
  authUser('GET').then(()=>{
    statusBox.textContent='تم تأكيد بريدك. اختر كلمة مرور لا تستخدمها في حسابات أخرى.';
    form.hidden=false;
  }).catch(()=>{token=null;statusBox.textContent='تعذر تأكيد الجلسة لهذا الحساب. تحقق من صلاحية الرابط والبريد.'});
}
form.onsubmit=async e=>{
  e.preventDefault();
  const pw=document.getElementById('password'),repeat=document.getElementById('repeat'),save=document.getElementById('save');
  if(pw.value!==repeat.value){statusBox.textContent='كلمتا المرور غير متطابقتين.';return}
  save.disabled=true;
  try {
    await authUser('PUT',{password:pw.value});
    form.reset();form.hidden=true;token=null;
    statusBox.textContent='تم الحفظ. افتح لوحة الإدارة وسجّل الدخول، ثم اختر ربط تطبيق المصادقة وامسح رمز QR وأدخل رمز التحقق.';
  } catch {statusBox.textContent='لم يتم تأكيد حفظ كلمة المرور. تحقق من الاتصال وصلاحية الجلسة ومتطلبات كلمة المرور.'}
  finally {save.disabled=false}
};
</script></html>`;
const servers = [];
for (const host of ['127.0.0.1','::1']) {
  const server=createServer((req,res)=>{
    if (req.headers.host!=='localhost:3000' || !['GET','HEAD'].includes(req.method)) {
      res.writeHead(403);res.end();return;
    }
    const path=req.url.split('?')[0];
    const content=path==='/admin'?panel:path==='/'||path==='/activate'?page:null;
    res.writeHead(content?200:404,{
      'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store',
      'Referrer-Policy':'no-referrer','X-Content-Type-Options':'nosniff',
      'Content-Security-Policy':"default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; connect-src "+settings.url+"; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
    });
    res.end(content??'');
  });
  server.listen(3000,host);
  servers.push(server);
}
setTimeout(()=>servers.forEach(server=>server.close()), 60*60*1000);
