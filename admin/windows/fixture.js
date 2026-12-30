(() => {
  window.fixtureErrors = [];
  addEventListener('error', e => window.fixtureErrors.push(e.message));
  addEventListener('securitypolicyviolation', e => window.fixtureErrors.push(e.violatedDirective));
  const factor = '11111111-1111-4111-8111-111111111111';
  const merchant = {id:'sample', code:'MBOS-TEST', status:'active'};
  const branches = [{branch:{id:'first', code:'B01', name:'الفرع الرئيسي'}}];
  let verified = false;
  const payments = [];
  const invoices = [];
  window.confirm = () => true;
  const reviews = [{request_id:'chg',device_id:'device-1',merchant_id:'sample',state:'pending',changes:{business_name:'الاسم المعتمد'}}];
  const plans = [{plan_code:'starter',amount_minor:12345,currency:'EGP',period_days:30,max_branches:2,max_devices:3,features:[]}];
  const codes = [
    {id:'used',code_last4:'USED',status:'consumed',expires_at:'2099-01-01T00:00:00Z'},
    {id:'expired',code_last4:'PAST',status:'issued',expires_at:'2020-01-01T00:00:00Z'},
  ];
  const subscription = {status:'active',grace_days:0};
  window.fetch = async (url, options) => {
    const path = new URL(url).pathname.replace('/functions/v1/gateway','');
    const reply = (data, ok=true) => ({ok, json:async()=>data});
    const admin = data => reply({data});
    const body = JSON.parse(options.body || '{}');
    if (path==='/auth/v1/token') return reply({access_token:'test'});
    if (path==='/auth/v1/user') return reply({factors:[{factor_type:'totp',id:factor,status:'verified'}]});
    if (path.endsWith('/challenge')) return reply({id:'challenge'});
    if (path.endsWith('/verify')) {
      verified = body.code==='123456';
      return reply({access_token:'test'});
    }
    if (path==='/auth/v1/logout') return reply({});
    if (!verified) return reply({error:'step-up MFA (aal2) is required'}, false);
    if (path==='/admin/me') return admin({email:'operator@example.invalid',role:'super_admin',aal:'aal2',
      permissions:['merchants:write','devices:write','billing:write']});
    if (path==='/admin/commercial') return admin({plans,invoices,profile_requests:reviews,requests:[],history:[],collections:[],trials:0,expiring:0,overdue:0});
    if (path==='/admin/merchants/sample/profile-review') {
      if (!body.approve || body.request_id!=='chg' || body.device_id!=='device-1') throw Error('Wrong review');
      Object.assign(merchant,reviews.shift().changes);
      return admin({});
    }
    if (path==='/admin/plans') { plans.push(body); return admin({}); }
    if (path==='/admin/merchants/sample/invoices') {
      if (!body.idempotency_key || body.plan_code!=='starter') throw Error('Invalid invoice');
      invoices.push({id:'invoice-1',merchant_id:'sample',plan_code:'starter',amount_minor:12345,paid_minor:0,currency:'EGP',status:'open',due_at:body.due_at,period_days:30});
      return admin({id:'invoice-1'});
    }
    if (path==='/admin/merchants/sample/branches/first' && options.method==='PATCH') { Object.assign(branches[0].branch,body); return admin({}); }
    if (path==='/admin/merchants/sample/devices/device-1/manage') return admin({});
    if (path==='/admin/kpis') return admin({merchants_total:2});
    if (path==='/admin/merchants') {
      if (options.method==='GET') return admin([{...merchant,merchant_id:merchant.id,merchant_code:merchant.code}]);
      if (body.business_preset!=='factory') throw Error('Missing factory preset');
      if (body.trial_days!==14 || body.grace_days!==0 || !body.start_trial || !body.idempotency_key) throw Error('initial period');
      Object.assign(merchant, body);
      return admin({merchant_code:merchant.code,merchant_id:merchant.id});
    }
    if (path==='/admin/merchants/sample') return admin({merchant,branches,subscription,payments,activation_codes:codes});
    if (path==='/admin/merchants/sample/payments') {
      if (body.amount_minor!==12345 || !body.idempotency_key || body.invoice_id!=='invoice-1') throw Error('Invalid test payment');
      window.payments = payments.push({...body, currency:'EGP'}); invoices[0].paid_minor += body.amount_minor; invoices[0].status='paid';
      return admin({});
    }
    if (path==='/admin/merchants/sample/branches') {
      branches.push({branch:{id:'second',code:'B02',name:body.name}});
      return admin({branch_id:'second'});
    }
    if (path==='/admin/merchants/sample/activation-codes' && body.branch_id==='second') {
      codes.unshift({id:'new-code',code_last4:'ONLY',kind:'operational',status:'issued',expires_at:'2099-01-01T00:00:00Z'});
      return admin({code:'TEST-ONLY'});
    }
    if (path==='/admin/merchants/sample/activation-codes/new-code/cancel' && body.reason==='test') {
      codes[0].status='cancelled';
      return admin({});
    }
    if (path==='/admin/merchants/sample/subscription') {
      if (body.action==='suspend' && body.reason==='test') subscription.status='suspended';
      window.reopened = body.action==='reactivate' && body.period_days===null;
      return admin({});
    }
    throw Error('Unrecognized test request '+path);
  };
})();
