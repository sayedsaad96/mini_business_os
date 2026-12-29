(() => {
  'use strict';
  const workspace = document.getElementById('workspace');
  const authSection = document.getElementById('authSection');
  document.querySelector('header h1').textContent = 'Mini Business Admin';
  document.querySelector('header .hint').textContent = 'إدارة التجار والفروع والاشتراكات';
  if (window.MBOS_DEPLOYMENT?.staging) {
    document.querySelector('header .hint').textContent = 'بيئة اختبار · ' + window.MBOS_DEPLOYMENT.url;
  }
  authSection.querySelector('h2').textContent = 'تسجيل دخول المسؤول';
  authSection.querySelector('p.muted').textContent = 'استخدم حساب الإدارة المرتبط بالخدمة. ستحتاج إلى تطبيق المصادقة لإكمال الدخول.';
  $('loginEmail').focus();
  $('d_payKey').readOnly = true;
  const back = document.createElement('button');
  back.type = 'button';
  back.className = 'ghost';
  back.textContent = 'العودة لتسجيل الدخول';
  back.addEventListener('click', () => $('logoutBtn').click());
  $('mfaBox').append(back);
  const mfaBox = $('mfaBox');
  new MutationObserver(() => {
    const pending = !mfaBox.classList.contains('hidden');
    $('loginForm').classList.toggle('hidden', pending);
    if (pending) $('mfaCode').focus();
  }).observe(mfaBox, {attributes: true, attributeFilter: ['class']});
  const syncWorkspace = () => {
    const active = !workspace.classList.contains('hidden');
    document.body.classList.toggle('desktop-workspace', active);
    if (active) $('loginPassword').value = '';
  };
  new MutationObserver(syncWorkspace).observe(workspace, { attributes: true, attributeFilter: ['class'] });
  syncWorkspace();

  document.querySelector('[data-tab="merchants"]').addEventListener('click', () => guard(loadMerchants));
  $('search').addEventListener('keydown', e => {
    if (e.key === 'Enter') guard(loadMerchants);
  });
})();
