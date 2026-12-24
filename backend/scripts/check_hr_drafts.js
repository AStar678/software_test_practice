'use strict';
// Exercise the real admin page in a fresh Chrome profile without a database or credentials.
const assert = require('node:assert/strict');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const {openBrowser, waitFor} = require('./browser_fixture');

async function main() {
  const server = http.createServer((req, res) => {
    if (!/^\/(admin\.html|admin\/[\w-]+\.js)$/.test(req.url)) {
      res.writeHead(204).end();
      return;
    }
    res.setHeader('Content-Type', req.url.endsWith('.js') ? 'text/javascript' : 'text/html; charset=utf-8');
    res.end(fs.readFileSync(path.join(__dirname, '../..', req.url)));
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  let browser;
  try {
    browser = await openBrowser('http://127.0.0.1:' + server.address().port + '/admin.html');
    assert(await waitFor(browser, "typeof openHrEmployee === 'function'"));
    const failures = await browser.evaluate(`(async () => {
      window.fetch = async url => Response.json(url.endsWith('/organization-plans')
        ? {departments:[], teams:[], positions:[]}
        : {displayName:'测试员工', duties:'原职责', items:[]});
      state.sessionPurpose = 'hr';
      state.user = {accountType:'employee'};
      enterConsole();
      const failures = [];
      let prompts = 0, discard = false;
      window.confirm = () => { prompts++; return discard; };
      for (const id of ['hrWorkContent','hrOtherTerms','hrContractCode','hrContractFile','hrDuties']) {
        for (const back of [true, false]) {
          const leave = () => (back ? $('hrBack') : document.querySelector('[data-tab="hr-notifications"]')).click();
          const target = back ? 'hr-employees' : 'hr-notifications';
          const check = (ok, step) => { if (!ok) failures.push([id, target, step]); };
          await openHrEmployee('one');
          const field = $(id);
          if (field.type === 'file') {
            const transfer = new DataTransfer();
            transfer.items.add(new File(['draft'], 'draft.pdf', {type:'application/pdf'}));
            field.files = transfer.files;
            field.dispatchEvent(new Event('change', {bubbles:true}));
          } else {
            field.value = '未保存的内容';
            field.dispatchEvent(new Event('input', {bubbles:true}));
          }
          const value = field.value;
          prompts = 0;
          discard = false;
          leave();
          check(prompts === 1 && state.activeTab === 'hr-employee' && field.value === value && value, 'cancel');
          discard = true;
          leave();
          check(prompts === 2 && state.activeTab === target, 'discard');
          await openHrEmployee('one');
          check(state.activeTab === 'hr-employee' && field.value === (id === 'hrDuties' ? '原职责' : ''), 'reopen');
          prompts = 0;
          discard = false;
          leave();
          check(prompts === 0 && state.activeTab === target, 'clean exit');
        }
      }
      return failures;
    })()`);
    assert.deepEqual(failures, []);
    assert.deepEqual(browser.errors, []);
    console.log('PASS 5 HR draft fields × 2 navigation paths');
  } finally {
    if (browser) browser.kill();
    server.close();
  }
}

main().then(() => process.exit(0), error => { console.error(error); process.exit(1); });
