'use strict';
const assert = require('node:assert/strict');
const {openBrowser, waitFor} = require('./browser_fixture');
const fixture = JSON.parse(process.env.PANDORA_DEMO_FIXTURE);

async function exercise(role, tabs) {
  const b = await openBrowser(fixture.base + '/', {width:1280,height:900});
  const ev = b.evaluate;
  async function ready(id) {
    assert(await waitFor(b, `state.activeTab === '${id}' && !$('tabStatus').textContent && !$('console').hidden`), id);
    assert(await ev("$('tabRetry').hidden"));
  }
  async function go(id) {
    await ev(`document.querySelector('[data-tab="${id}"]').click()`);
    await ready(id);
  }
  try {
    assert(await waitFor(b, "typeof selectTab==='function'"));
    await ev(`window.calls=[];
      const sendRequest=window.fetch;
      window.fetch=async (url,opts)=>{
        calls.push(url);
        if (window.failOnce && url.endsWith('/organization')) {
          window.failOnce=false;
          throw Error('offline');
        }
        const response=await sendRequest(url,opts);
        if (window.delayOnce && url.endsWith('/employees/search')) {
          window.delayOnce=false;
          await new Promise(resolve=>window.release=resolve);
        }
        return response;
      };
      $('loginType').value='${role==='admin'?'admin':'employee'}';
      $('accountName').value=${JSON.stringify(fixture.identities[role].identifier)};
      $('password').value='111';
      $('loginButton').click()`);
    await ready(tabs[0]);
    assert.equal(await ev("calls.filter(url=>url.endsWith('/employees/search')).length"),1);
    for (const id of [...tabs.slice(1), ...tabs]) {
      const before = await ev('calls.length');
      await go(id);
      assert(await ev('calls.length') > before, id);
    }
    await go(tabs[0]);
    const field = role==='admin'?'employeeQuery':'hrQuery';
    await ev(`$('${field}').value='亚里';window.delayOnce=true;document.querySelector('nav button').click()`);
    assert(await waitFor(b,'!!window.release'));
    await go(tabs[1]);
    await ev(`$('${field}').value='苏格'`);
    await go(tabs[0]);
    await ev('window.release()');
    const rows = role==='admin'?'employeeRows':'hrRows';
    assert(await waitFor(b,`$('${rows}').textContent.includes('苏格拉底') && !$('${rows}').textContent.includes('亚里士多德')`));
    if (role==='admin') {
      await go('account');
      await ev("$('adminDisplayName').value='未保存';$('adminDisplayName').dispatchEvent(new Event('input',{bubbles:true}))");
      await go('company');
      await go('account');
      assert.equal(await ev("$('adminDisplayName').value"),'未保存');
      await ev("window.failOnce=true;document.querySelector('[data-tab=positions]').click()");
      assert(await waitFor(b,"!$('tabRetry').hidden"));
      await ev("dismissMessages();$('tabRetry').click()");
      await ready('positions');
    } else {
      assert(!await ev("calls.some(url=>url.includes('/admin/company')||url.includes('/admin/account')||url.includes('/admin/hr-access'))"));
      await ev(`openHrEmployee('${fixture.identities.employee.id}');document.querySelector('[data-tab=hr-expiry]').click()`);
      await ready('hr-expiry');
      await go('hr-employees');
      await ev(`openHrEmployee('${fixture.identities.employee.id}')`);
      await ready('hr-employee');
      assert.equal(await ev("$('hrDuties').value"),'重复准备保留的人事编辑');
    }
    assert.deepEqual(b.errors,[]);
    console.log('PASS',role,tabs);
  } finally { await b.kill(); }
}
(async () => {
  await exercise('admin',['employees','hr-access','organization','positions','account','company','history','notifications','crm-import']);
  await exercise('hr-head',['hr-employees','hr-expiry','hr-notifications','hr-account']);
})().then(()=>process.exit(0),e=>{console.error(e);process.exit(1);});
