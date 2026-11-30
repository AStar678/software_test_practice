'use strict';
// Real Chrome regression for the refined task workflow change: readable admin history,
// per-field employee validation and the employee task form's managed relation.
const path = require('path');
const {openBrowser, waitFor, sleep} = require('./browser_fixture');
const fixture = JSON.parse(process.env.PANDORA_REFINE_WORKFLOW_FIXTURE || '{}');
const out = path.resolve(__dirname, '../../output/refine-task-workflows');

function check(name, pass, evidence) {
  console.log((pass ? 'PASS ' : 'FAIL ') + name);
  if (!pass) throw new Error(name + ' -> ' + JSON.stringify(evidence));
}

async function loginAdmin(browser) {
  const ev = browser.evaluate;
  await waitFor(browser, "typeof login==='function' && !!document.getElementById('loginButton')");
  await ev(`document.getElementById('accountName').value=${JSON.stringify(fixture.admin)};` +
    `document.getElementById('password').value=${JSON.stringify(fixture.password)};` +
    "document.getElementById('loginButton').click()");
  check('administrator console opens', await waitFor(browser,
    "!document.getElementById('console').hidden && document.querySelectorAll('#employeeRows tr').length>0", 20000));
}

async function checkHistory(browser) {
  const ev = browser.evaluate;
  await ev("selectTab('history',document.querySelector('[data-tab=history]'))");
  await waitFor(browser, "document.querySelectorAll('#historyRows tr').length>0");
  await ev(`document.getElementById('historyQuery').value=${JSON.stringify(fixture.historyTitle)};` +
    "document.getElementById('historySearch').click()");
  const rowReady = await waitFor(browser,
    `document.getElementById('historyRows').textContent.includes(${JSON.stringify(fixture.historyTitle)})`);
  check('history search finds the seeded task', rowReady);
  await ev(`(()=>{const row=[...document.querySelectorAll('#historyRows tr')].find(r=>r.textContent.includes(${JSON.stringify(fixture.historyTitle)}));row.querySelector('[data-history-task]').click()})()`);
  check('history detail opens', await waitFor(browser,
    "!document.getElementById('historyDetail').hidden && document.getElementById('historyDetail').textContent.includes('版本与负责人顺序')"));
  const text = await ev("document.getElementById('historyDetail').innerText");
  const rawCodes = ['applied', 'proposed', 'rejected', 'withdrawn', 'expired', 'todo', 'doing', 'done',
    'urgent', 'high', 'medium', 'low', 'business-owner', 'original-creator', 'field_change',
    'version_applied', 'request_submitted', 'assigneeIds', 'startAt', 'dueAt', 'allDay', 'undefined', 'null'];
  const leaked = rawCodes.filter((code) => new RegExp('(^|[^A-Za-z])' + code + '([^A-Za-z]|$)').test(text));
  check('history renders no internal status, action, field or value codes', leaked.length === 0,
    {leaked, sample: text.slice(0, 600)});
  check('history shows readable version status and execution state',
    text.includes('已生效') && (text.includes('已完成') || text.includes('进行中') || text.includes('待办')), text.slice(0, 500));
  check('all-day history keeps both stored dates', /\d{4}-\d{2}-\d{2} 至 \d{4}-\d{2}-\d{2}/.test(text), text.slice(0, 700));
  check('timed history keeps both stored timestamps', /\d{4}\/\d{1,2}\/\d{1,2} \d{2}:\d{2}/.test(text), text.slice(0, 700));
  check('missing or empty schedule separators are not rendered',
    !/—\s*—/.test(text) && !text.includes('开始日期不可用') && !text.includes('截止日期不可用')
    && !/\d{4}-\d{2}-\d{2}\s+至\s*$/.test(text) && !/^\s*至\s+\d{4}-\d{2}-\d{2}/m.test(text));
  check('an unresolved person reference shows a Chinese placeholder',
    text.includes('未知人员') && !text.includes('ghost-person'), text.slice(0, 800));
  check('real description, review comment and reason text are preserved verbatim',
    text.includes('原始说明（含 <标签>）') && text.includes('新说明 & 保留') && text.includes('真实审核意见<保留>'),
    text.slice(0, 900));
  check('history exposes names, not internal person ids',
    !new RegExp(fixture.employeeId).test(text) && text.includes('alpha-one-employee'), text.slice(0, 500));

  // V-004: an unrecognized structured field must not echo its legacy internal value, while a
  // free-text description carrying the very same literal stays verbatim.
  const opCells = await ev(`(()=>{const tables=[...document.querySelectorAll('#historyDetail table')];
    const ops=tables.find(t=>t.previousElementSibling && t.previousElementSibling.textContent.includes('操作记录'));
    return ops ? [...ops.querySelectorAll('tbody tr')].map(r=>[...r.querySelectorAll('td')].map(td=>td.innerText.trim())) : []})()`);
  const unknownRow = opCells.find((cells) => (cells[2] || '').includes('其他字段'));
  check('an unknown structured history value uses a Chinese placeholder',
    !!unknownRow && unknownRow[3] === '未知字段值' && unknownRow[4] === '未知字段值'
    && !unknownRow.join(' ').includes(fixture.legacyStructured), unknownRow);
  const freeTextRow = opCells.find((cells) => cells[3] === fixture.legacyStructured
    && cells[4] === fixture.legacyFreeText);
  check('a free-text description keeps the same literal verbatim', !!freeTextRow,
    {literal: fixture.legacyStructured, rows: opCells});

  // V-003: timed history must use the server's company timezone, not the browser's local zone.
  check('timed history uses the company timezone in the default browser zone',
    text.includes(fixture.timedText), {expected: fixture.timedText, sample: text.slice(0, 900)});
  await browser.send('Emulation.setTimezoneOverride', {timezoneId: 'America/Los_Angeles'});
  try {
    await ev("document.getElementById('historyDetail').innerHTML=''");
    await ev(`(()=>{const row=[...document.querySelectorAll('#historyRows tr')].find(r=>r.textContent.includes(${JSON.stringify(fixture.historyTitle)}));row.querySelector('[data-history-task]').click()})()`);
    const rerendered = await waitFor(browser,
      "!document.getElementById('historyDetail').hidden && document.getElementById('historyDetail').textContent.includes('版本与负责人顺序')");
    const textInLosAngeles = await ev("document.getElementById('historyDetail').innerText");
    check('timed history keeps the company dates in another browser timezone',
      rerendered && textInLosAngeles.includes(fixture.timedText),
      {expected: fixture.timedText, sample: textInLosAngeles.slice(0, 900)});
    check('all-day history keeps its stored dates in another browser timezone',
      /\d{4}-\d{2}-\d{2} 至 \d{4}-\d{2}-\d{2}/.test(textInLosAngeles), textInLosAngeles.slice(0, 700));
  } finally {
    await browser.send('Emulation.setTimezoneOverride', {timezoneId: ''});
  }
}

async function checkEmployeeFields(browser) {
  const ev = browser.evaluate;
  await ev("selectTab('employees',document.querySelector('[data-tab=employees]'))");
  await waitFor(browser, `!!document.querySelector('[data-edit="${fixture.legacyEmployeeId}"]')`);
  await ev(`document.querySelector('[data-edit="${fixture.legacyEmployeeId}"]').click()`);
  check('legacy employee edit dialog opens', await waitFor(browser,
    "document.getElementById('employeeDialog').open && document.getElementById('fDisplayName').value===" +
    JSON.stringify(fixture.legacyEmployeeName)));
  await ev("document.getElementById('fHireDate').value='2020-02-02';document.getElementById('employeeSave').click()");
  check('editing another field ignores the unchanged legacy name and phone', await waitFor(browser,
    "!document.getElementById('employeeDialog').open && state.editing===null", 20000), await ev(
      "document.getElementById('employeeError').textContent"));
  const saved = await ev(`api('GET','/api/v1/admin/employees/${fixture.legacyEmployeeId}').then(r=>r.body)`);
  check('the legacy name and login key are not rewritten', saved.displayName === fixture.legacyEmployeeName
    && saved.loginPhone === '123', saved);

  await ev(`document.querySelector('[data-edit="${fixture.legacyEmployeeId}"]').click()`);
  await waitFor(browser, "document.getElementById('employeeDialog').open");
  await ev("document.getElementById('fDisplayName').value='坏2';document.getElementById('employeeSave').click()");
  check('an invalid changed name is reported at the field',
    await waitFor(browser, "document.getElementById('fDisplayNameError').textContent.includes('姓名')"),
    await ev("document.getElementById('fDisplayNameError').textContent"));
  check('an invalid field keeps the dialog open without a write', await ev(
    "document.getElementById('employeeDialog').open && document.getElementById('employeeDialog').textContent.includes('姓名')"));
  await ev("document.getElementById('fDisplayName').value='旧名2';document.getElementById('fPhone').value='139-7777-0001';document.getElementById('employeeSave').click()");
  check('an invalid changed phone is reported at its own field',
    await waitFor(browser, "document.getElementById('fPhoneError').textContent.includes('11位数字')"),
    await ev("document.getElementById('fPhoneError').textContent"));
  await ev("document.getElementById('employeeCancel').click()");

  await ev("document.getElementById('employeeNew').click()");
  check('onboarding dialog opens', await waitFor(browser,
    "document.getElementById('onboardingDialog').open && !!document.getElementById('oDisplayName')"));
  await ev("document.getElementById('oDisplayName').value='员工2';document.getElementById('oPhone').value='13977770201';" +
    "document.getElementById('onboardingSave').click()");
  check('onboarding reports an invalid name at the field',
    await waitFor(browser, "document.getElementById('oDisplayNameError').textContent.includes('姓名')"),
    await ev("document.getElementById('oDisplayNameError').textContent"));
  await ev("document.getElementById('oDisplayName').value='王Alice';document.getElementById('oPhone').value='1397777020';" +
    "document.getElementById('onboardingSave').click()");
  check('onboarding reports an invalid phone at the field',
    await waitFor(browser, "document.getElementById('oPhoneError').textContent.includes('11位数字')"));
  await ev("document.getElementById('onboardingCancel').click()");

  // V-006: the shared 100-character limit counts characters, not UTF-16 units, on the page too.
  const supplementary = await ev(
    "(()=>{const cp=String.fromCodePoint(0x20000);return {ok:employeeNameFieldError(cp.repeat(100))," +
    "tooLong:employeeNameFieldError(cp.repeat(101))}})()");
  check('the admin name rule counts supplementary-plane Han characters as one 字',
    supplementary.ok === '' && supplementary.tooLong.includes('100'), supplementary);
}

async function checkEmployeeTaskForm() {
  const browser = await openBrowser(fixture.base + '/', {width: 390, height: 844, mobile: true});
  const ev = browser.evaluate;
  try {
    check('employee login form ready', await waitFor(browser,
      "!!document.getElementById('backend-login') && Pandora.idle()", 20000));
    await ev(`document.getElementById('login-user').value=${JSON.stringify(fixture.managedEmployee.identifier)};` +
      `document.getElementById('login-password').value=${JSON.stringify(fixture.password)};` +
      "document.getElementById('backend-login').requestSubmit()");
    check('employee session opens', await waitFor(browser,
      `Pandora.ready && Pandora.idle() && Pandora.data.me.id===${JSON.stringify(fixture.managedEmployee.id)}`, 20000));
    await ev("setPage('view')");
    await waitFor(browser, "Pandora.idle()");
    const opened = await ev(`(()=>{const entry=document.querySelector('.p-table-entry');if(entry){entry.click();return true}return false})()`);
    check('task form entry is available', opened);
    check('task form loads', await waitFor(browser,
      "Pandora.taskForm.state.loaded && !Pandora.taskForm.state.loading && !Pandora.taskForm.state.error", 20000));
    const options = await ev("Array.from(document.getElementById('p-filter-relation').options).map(o=>o.textContent)");
    check('the relation filter offers 我管理', options.includes('我管理'), options);
    await ev("document.getElementById('p-filter-relation').value='managed';" +
      "document.getElementById('p-filter-relation').dispatchEvent(new Event('change',{bubbles:true}))");
    check('managed filter loads the managed-only task', await waitFor(browser,
      `Pandora.taskForm.state.filters.relation==='managed' && Pandora.taskForm.state.loaded && !Pandora.taskForm.state.loading`, 20000));
    const managed = await ev(`({rows:document.querySelectorAll('[data-task-row]').length,text:document.getElementById('p-table-body').innerText,tag:!!document.querySelector('.p-table-tag.is-managed'),onlyVisible:!!document.querySelector('.p-table-tag:not(.is-managed):not(.is-own):not(.is-created)')})`);
    check('the managed-only task appears with a readable management tag',
      managed.rows === 1 && managed.text.includes(fixture.managedTitle) && managed.tag && !managed.onlyVisible, managed);
    await ev("document.getElementById('p-filter-relation').value='own';" +
      "document.getElementById('p-filter-relation').dispatchEvent(new Event('change',{bubbles:true}))");
    check('the managed-only task is absent from 我负责', await waitFor(browser,
      `Pandora.taskForm.state.filters.relation==='own' && Pandora.taskForm.state.loaded && !Pandora.taskForm.state.loading`, 20000));
    check('我负责 does not show the managed-only task', await ev(
      `!document.getElementById('p-table-body').innerText.includes(${JSON.stringify(fixture.managedTitle)})`));
    await ev("document.getElementById('p-filter-relation').value='all';" +
      "document.getElementById('p-filter-relation').dispatchEvent(new Event('change',{bubbles:true}))");
    check('全部 shows the managed-only task', await waitFor(browser,
      `Pandora.taskForm.state.filters.relation==='all' && Pandora.taskForm.state.loaded && !Pandora.taskForm.state.loading`, 20000));
    check('全部 keeps the managed task', await ev(
      `document.getElementById('p-table-body').innerText.includes(${JSON.stringify(fixture.managedTitle)})`));
    await ev("document.getElementById('p-filter-relation').value='managed';" +
      "document.getElementById('p-filter-relation').dispatchEvent(new Event('change',{bubbles:true}))");
    await waitFor(browser, "Pandora.taskForm.state.filters.relation==='managed' && Pandora.taskForm.state.loaded", 20000);
    await ev("document.getElementById('p-filter-query').value='浏览器';" +
      "document.getElementById('p-filter-query').dispatchEvent(new Event('input',{bubbles:true}))");
    check('name search composes with the managed filter', await waitFor(browser,
      "Pandora.taskForm.state.filters.query==='浏览器' && Pandora.taskForm.state.loaded && " +
      "document.querySelectorAll('[data-task-row]').length===1", 20000));
    const back = await ev(`(()=>{const button=document.querySelector('[data-action=task-table-close]');if(!button)return false;button.click();return true})()`);
    check('return from the form is available', back);
    check('return restores the calendar page', await waitFor(browser,
      "state.viewPage==='calendar' && !document.getElementById('p-table-body')"), 12000);
    check('no uncaught browser exception occurred', browser.errors.length === 0, browser.errors);
  } finally {
    browser.kill();
  }
}

(async () => {
  require('fs').mkdirSync(out, {recursive: true});
  const admin = await openBrowser(fixture.base + '/admin.html', {width: 1440, height: 900, mobile: false});
  try {
    await loginAdmin(admin);
    await checkHistory(admin);
    await checkEmployeeFields(admin);
    await admin.screenshot(path.join(out, 'admin-history.png'));
    check('no uncaught admin browser exception occurred', admin.errors.length === 0, admin.errors);
  } finally {
    admin.kill();
  }
  await checkEmployeeTaskForm();
})().catch((error) => { console.error(error.stack || error); process.exit(1); });
