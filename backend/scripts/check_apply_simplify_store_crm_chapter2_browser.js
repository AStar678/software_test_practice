#!/usr/bin/env node
'use strict';
// Real Chrome acceptance for simplify-store-crm chapter 2: PC login/session restore and the
// fixed-store administrator import flow.
const fs = require('fs');
const path = require('path');
const {openBrowser, waitFor} = require('./browser_fixture');

const fixture = JSON.parse(process.env.PANDORA_STORE_CRM_BROWSER || '{}');
const base = fixture.base;
const output = fixture.output || path.resolve(__dirname, '../../audit/simplify-store-crm/chapter2-browser.json');
const screenshotDir = fixture.screenshotDir || path.dirname(output);
const report = {updated: new Date().toISOString(), checks: []};
const js = value => JSON.stringify(value);

function check(name, condition, evidence) {
  report.checks.push({check: name, pass: !!condition, evidence: evidence === undefined ? null : evidence});
  console.log((condition ? 'PASS ' : 'FAIL ') + name);
  if (!condition) throw new Error(name + (evidence === undefined ? '' : ' -> ' + JSON.stringify(evidence)));
}

function writeReport() {
  fs.mkdirSync(path.dirname(output), {recursive: true});
  fs.writeFileSync(output, JSON.stringify(report, null, 2) + '\n');
}

(async () => {
  const browser = await openBrowser(base + '/admin.html', {width: 1440, height: 900, mobile: false});
  const ev = browser.evaluate;
  const shots = [];
  try {
    await waitFor(browser, "typeof login==='function' && typeof crmImportLoad==='function'");

    const loginOptions = await ev(`Array.from(document.getElementById('loginType').options).map(o => ({value:o.value, text:o.textContent}))`);
    check('PC login offers only the independent administrator and authorized HR identities',
      loginOptions.length === 2 && loginOptions[0].value === 'admin' && loginOptions[1].value === 'employee'
      && loginOptions.every(option => option.value !== 'founder'),
      loginOptions);
    check('the founder import login mode and its wording are removed',
      await ev(`!document.body.textContent.includes('创始人 · 客户导入') &&
        !document.querySelector('#loginType option[value=founder]')`));

    await ev(`document.getElementById('accountName').value=${js(fixture.admin.identifier)};
      document.getElementById('password').value=${js(fixture.admin.password)};
      document.getElementById('loginButton').click();`);
    const adminEntered = await waitFor(browser,
      `state.token && state.user && state.user.accountType==='admin' && state.sessionPurpose==='app'
        && !document.getElementById('console').hidden && state.structure
        && state.tabs.some(([id])=>id==='employees') && state.tabs.some(([id])=>id==='crm-import')`, 25000);
    check('administrator logs into the full administrator console with the import tab',
      adminEntered && await ev("document.querySelector('nav [data-tab=crm-import]') !== null"),
      await ev("({who:$('who').textContent, tabs:state.tabs, purpose:state.sessionPurpose, who:$('who').textContent})"));

    await ev("document.querySelector('nav [data-tab=crm-import]').click()");
    const tabReady = await waitFor(browser,
      `state.activeTab==='crm-import' && document.getElementById('tab-crm-import').classList.contains('active')
        && document.getElementById('crmImportBatches').children.length > 0`, 15000);
    check('the import tab opens and reads the batch endpoint', tabReady);
    check('generic source and mapping controls are removed from the import UI',
      await ev(`['crmImportSource','crmImportSourceName','crmImportName','crmImportRecord','crmImportLabels']
        .every(id => !document.getElementById(id))
        && ['已有来源','新来源名称','客户名称列','记录标识列','字段展示标签']
          .every(text => !document.getElementById('tab-crm-import').textContent.includes(text))
        && document.getElementById('tab-crm-import').querySelectorAll('select').length === 1`));
    check('the fixed-store import page is localized and starts with an empty batch list',
      await ev(`document.querySelector('#tab-crm-import h2').textContent==='商城客户导入'
        && document.getElementById('crmImportBatches').textContent.includes('暂无导入批次')
        && document.getElementById('crmImportSheet').options[0].textContent==='自动识别商城订单表'`));

    async function putFile(workbook) {
      return ev(`(() => {
        const raw = atob(${js(workbook.base64)});
        const bytes = Uint8Array.from(raw, c => c.charCodeAt(0));
        const file = new File([bytes], ${js(workbook.fileName)},
          {type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'});
        const transfer = new DataTransfer(); transfer.items.add(file);
        const input = document.getElementById('crmImportFile');
        input.files = transfer.files; input.dispatchEvent(new Event('change', {bubbles: true}));
        return input.files.length;
      })()`);
    }

    const valid = fixture.workbooks.valid;
    await putFile(valid);
    const validSheets = await waitFor(browser,
      `crmWorkbookSheets.length===2 && document.getElementById('crmImportSheet').options.length===3
        && document.getElementById('crmImportSheet').value==='订单'`, 15000);
    check('choosing a workbook reads its sheets and preselects the detectable store order sheet',
      validSheets && await ev(`Array.from(document.getElementById('crmImportSheet').options).map(o=>o.value).join('|') === '|说明|订单'`),
      await ev("({sheets:crmWorkbookSheets.map(s=>s.name), options:Array.from(crmImportSheet.options).map(o=>o.value), value:crmImportSheet.value})"));

    await ev("document.getElementById('crmImportPreview').click()");
    const validPreview = await waitFor(browser,
      `crmCurrentBatch && crmCurrentBatch.fileName===${js(valid.fileName)}
        && crmCurrentBatch.status==='preview' && crmCurrentBatch.preview && crmCurrentBatch.preview.confirmable===true`, 20000);
    check('admin preview recognizes reordered fixed headers without mapping configuration',
      validPreview && await ev(`crmCurrentBatch.sourceKey==='store' && crmCurrentBatch.sourceName==='商城'
        && crmCurrentBatch.sheet==='订单' && crmCurrentBatch.mapping.fixedStoreVersion !== undefined
        && crmCurrentBatch.preview.customers.length===1
        && crmCurrentBatch.preview.customers[0].action==='new'`),
      await ev("({error:$('crmImportError').textContent, status:crmCurrentBatch&&crmCurrentBatch.status, preview:crmCurrentBatch&&crmCurrentBatch.preview&&crmCurrentBatch.preview.totals})"));
    check('preview shows the real operator, source batch and localized summary and row labels',
      await ev(`(() => {
        const text = document.getElementById('crmImportResult').textContent;
        return text.includes('操作人：' + ${js(fixture.admin.displayName)})
          && text.includes('工作表：订单') && text.includes('原行 2')
          && text.includes('浏览器新客户') && text.includes('会员及累计')
          && text.includes('会员到期日：未设置 → 2027-06-30')
          && text.includes('订单编号：未设置 → BROWSER-NEW-001')
          && text.includes('商品信息：未设置 → 浏览器验收礼盒')
          && text.includes('2027-06-30') && text.includes('66.00')
          && text.includes(${js(valid.fileName)});
      })()`),
      await ev("document.getElementById('crmImportResult').textContent.slice(0, 2000)"));
    check('a conflict-free preview enables the browser confirm action',
      await ev(`!document.getElementById('crmImportConfirm').disabled
        && crmCurrentBatch.preview.confirmable === true && crmCurrentBatch.creatorName === ${js(fixture.admin.displayName)}`));
    check('the recent batch list shows the preview with the real operator and source',
      await waitFor(browser, `document.getElementById('crmImportBatches').textContent.includes(${js(valid.fileName)})
        && document.getElementById('crmImportBatches').textContent.includes('待确认')
        && document.getElementById('crmImportBatches').textContent.includes('操作人 ${fixture.admin.displayName}')`));

    shots.push('chapter2-browser-preview.png');
    await browser.screenshot(path.join(screenshotDir, 'chapter2-browser-preview.png'));
    await ev("document.getElementById('crmImportConfirm').click()");
    const validConfirmed = await waitFor(browser,
      `crmCurrentBatch && crmCurrentBatch.fileName===${js(valid.fileName)}
        && crmCurrentBatch.status==='confirmed' && crmCurrentBatch.result`, 20000);
    check('administrator confirms the valid batch through the browser and sees the real confirmer',
      validConfirmed && await ev(`crmCurrentBatch.confirmerName===${js(fixture.admin.displayName)}
        && crmCurrentBatch.confirmedBy===${js(fixture.admin.id)}
        && crmCurrentBatch.result.totals.createdCustomers===1
        && crmCurrentBatch.result.totals.createdDetails===1
        && document.getElementById('crmImportResult').textContent.includes('导入完成')
        && document.getElementById('crmImportResult').textContent.includes('确认人 ${fixture.admin.displayName}')
        && document.getElementById('crmImportConfirm').disabled`),
      await ev("({error:$('crmImportError').textContent, status:crmCurrentBatch&&crmCurrentBatch.status, result:crmCurrentBatch&&crmCurrentBatch.result&&crmCurrentBatch.result.totals})"));
    check('the confirmed batch appears in recent batches with its real operator and time',
      await waitFor(browser, `document.getElementById('crmImportBatches').textContent.includes(${js(valid.fileName)})
        && document.getElementById('crmImportBatches').textContent.includes('已确认')
        && document.getElementById('crmImportBatches').textContent.includes('操作人 ${fixture.admin.displayName}')`));
    const validBatchId = await ev('crmCurrentBatch.id');
    await ev(`window.__crmPreviousBatch = crmCurrentBatch;
      (() => { const button = Array.from(document.querySelectorAll('#crmImportBatches button'))
        .find(item => item.textContent.includes(${js(valid.fileName)})); if (button) button.click(); })()`);
    check('the recent batch button reloads the confirmed batch detail',
      await waitFor(browser, `crmCurrentBatch !== window.__crmPreviousBatch
        && crmCurrentBatch && crmCurrentBatch.id===${js(validBatchId)}
        && crmCurrentBatch.status==='confirmed' && crmCurrentBatch.result`));

    const conflict = fixture.workbooks.conflict;
    await putFile(conflict);
    const conflictSheets = await waitFor(browser,
      `crmCurrentBatch===null && crmWorkbookSheets.length===1 && crmWorkbookSheets[0].name==='订单'
        && document.getElementById('crmImportSheet').options.length===2
        && document.getElementById('crmImportSheet').value==='订单'`, 15000);
    check('choosing another file clears the previous preview and reads the conflict workbook', conflictSheets,
      await ev(`({status:crmCurrentBatch && crmCurrentBatch.status,
        sheets:crmWorkbookSheets.map(sheet => sheet.name),
        options:Array.from(document.getElementById('crmImportSheet').options).map(option => option.value),
        value:document.getElementById('crmImportSheet').value,
        files:document.getElementById('crmImportFile').files.length,
        error:document.getElementById('crmImportError').textContent,
        result:document.getElementById('crmImportResult').textContent.slice(0, 300)})`));
    await ev("document.getElementById('crmImportPreview').click()");
    const conflictPreview = await waitFor(browser,
      `crmCurrentBatch && crmCurrentBatch.fileName===${js(conflict.fileName)}
        && crmCurrentBatch.status==='preview' && crmCurrentBatch.preview
        && crmCurrentBatch.preview.confirmable===false`, 20000);
    const ambiguity = fixture.ambiguous;
    check('an ambiguous same-name preview blocks confirmation and shows both readable candidates',
      conflictPreview && await ev(`(() => {
        const text = document.getElementById('crmImportResult').textContent;
        const select = Array.from(document.querySelectorAll('#crmImportResult select'))
          .find(item => item.getAttribute('aria-label') === ${js(ambiguity.name + '的匹配客户')});
        const labels = select ? Array.from(select.options).map(option => option.textContent) : [];
        return document.getElementById('crmImportConfirm').disabled === true
          && text.includes('用户名称匹配到多个客户，请选择要导入的客户')
          && select && select.options.length === 3
          && labels.some(label => label.includes('个人') && label.includes(${js(ambiguity.personalPhone)}))
          && labels.some(label => label.includes('企业') && label.includes(${js(ambiguity.companyPhone)}))
          && [select.options[1].value, select.options[2].value].sort().join('|')
            === [${js(ambiguity.personalId)}, ${js(ambiguity.companyId)}].sort().join('|');
      })()`),
      await ev("({error:$('crmImportError').textContent, status:crmCurrentBatch&&crmCurrentBatch.status, confirmable:crmCurrentBatch&&crmCurrentBatch.preview&&crmCurrentBatch.preview.confirmable})"));
    check('candidate projection keeps only id, name, kind, phone and email and renders no internal IDs',
      await ev(`(() => {
        const issue = crmCurrentBatch.preview.customers[0].issues
          .find(entry => entry.code==='AMBIGUOUS_CUSTOMER');
        const keys = issue.details.map(candidate => Object.keys(candidate).sort().join(','));
        const text = document.getElementById('crmImportResult').innerText;
        return issue && issue.details.length===2
          && keys.every(joined => joined==='email,id,kind,name,phone')
          && !text.includes(${js(ambiguity.personalId)}) && !text.includes(${js(ambiguity.companyId)});
      })()`));
    shots.push('chapter2-browser-conflict.png');
    await browser.screenshot(path.join(screenshotDir, 'chapter2-browser-conflict.png'));

    await ev(`(() => {
      const select = Array.from(document.querySelectorAll('#crmImportResult select'))
        .find(item => item.getAttribute('aria-label') === ${js(ambiguity.name + '的匹配客户')});
      select.value = ${js(ambiguity.companyId)};
      const button = Array.from(select.parentElement.querySelectorAll('button'))
        .find(item => item.textContent === '确认匹配');
      button.click();
    })()`);
    const resolved = await waitFor(browser,
      `crmCurrentBatch && crmCurrentBatch.fileName===${js(conflict.fileName)}
        && crmCurrentBatch.status==='preview' && crmCurrentBatch.preview
        && crmCurrentBatch.preview.confirmable===true`, 20000);
    check('selecting the matching candidate in the browser resolves the conflict',
      resolved && await ev(`crmCurrentBatch.preview.customers[0].action==='updated'
        && !document.getElementById('crmImportResult').textContent.includes('请选择匹配客户')
        && !document.getElementById('crmImportConfirm').disabled`),
      await ev("({error:$('crmImportError').textContent, confirmable:crmCurrentBatch&&crmCurrentBatch.preview&&crmCurrentBatch.preview.confirmable})"));
    await ev("document.getElementById('crmImportConfirm').click()");
    const conflictConfirmed = await waitFor(browser,
      `crmCurrentBatch && crmCurrentBatch.fileName===${js(conflict.fileName)}
        && crmCurrentBatch.status==='confirmed' && crmCurrentBatch.result`, 20000);
    check('the resolved conflict batch confirms and records the real confirmer',
      conflictConfirmed && await ev(`crmCurrentBatch.confirmerName===${js(fixture.admin.displayName)}
        && crmCurrentBatch.result.totals.updatedCustomers===1
        && document.getElementById('crmImportResult').textContent.includes('导入完成')
        && document.querySelectorAll('#crmImportBatches button').length >= 2`),
      await ev("({error:$('crmImportError').textContent, status:crmCurrentBatch&&crmCurrentBatch.status})"));
    check('recent batches list both confirmed imports with real operator and source',
      await waitFor(browser, `(() => {
        const items = Array.from(document.querySelectorAll('#crmImportBatches button')).map(item => item.textContent);
        return items.some(text => text.includes(${js(valid.fileName)}) && text.includes('已确认'))
          && items.some(text => text.includes(${js(conflict.fileName)}) && text.includes('已确认'))
          && items.filter(text => text.includes('操作人 ${fixture.admin.displayName}')).length >= 2
          && items.every(text => text.includes('商城'));
      })()`));

    const invalid = fixture.workbooks.invalid;
    await putFile(invalid);
    check('choosing the invalid workbook refreshes its sheet list',
      await waitFor(browser, `crmCurrentBatch===null && crmWorkbookSheets.length===1
        && crmWorkbookSheets[0].name==='无效订单'
        && Array.from(document.getElementById('crmImportSheet').options).some(o => o.value==='无效订单')`, 15000));
    await ev("document.getElementById('crmImportPreview').click()");
    const failed = await waitFor(browser,
      `crmCurrentBatch && crmCurrentBatch.fileName===${js(invalid.fileName)}
        && crmCurrentBatch.status==='failed' && crmCurrentBatch.error`, 20000);
    check('invalid workbook preview reports the missing required column and disables confirmation',
      failed && await ev(`crmCurrentBatch.error.issues.some(issue => issue.code==='MISSING_COLUMN')
        && document.getElementById('crmImportResult').textContent.includes('无法预览')
        && document.getElementById('crmImportResult').textContent.includes('缺少必需列：订单编号')
        && document.getElementById('crmImportConfirm').disabled`),
      await ev("({error:$('crmImportError').textContent, status:crmCurrentBatch&&crmCurrentBatch.status, issues:crmCurrentBatch&&crmCurrentBatch.error&&crmCurrentBatch.error.issues})"));
    check('the failed batch is listed as unable to preview',
      await waitFor(browser, `document.getElementById('crmImportBatches').textContent.includes(${js(invalid.fileName)})
        && document.getElementById('crmImportBatches').textContent.includes('无法预览')`));

    await browser.send('Page.reload', {ignoreCache: true});
    check('a page refresh restores the administrator session and the administrator console',
      await waitFor(browser,
        `state.token && state.user && state.user.accountType==='admin' && state.structure
          && !document.getElementById('console').hidden && state.tabs.some(([id])=>id==='crm-import')`, 25000)
      && await ev("localStorage.getItem('pandora.admin.token')!==null"));
    await ev("document.querySelector('nav [data-tab=crm-import]').click()");
    check('after refresh the saved batches load again with the real operator',
      await waitFor(browser, `state.activeTab==='crm-import'
        && document.querySelectorAll('#crmImportBatches button').length>=3
        && document.getElementById('crmImportBatches').textContent.includes(${js(valid.fileName)})
        && document.getElementById('crmImportBatches').textContent.includes('操作人 ${fixture.admin.displayName}')`, 15000));
    await ev("document.getElementById('logout').click()");
    check('logout returns to the login screen and clears the saved administrator token',
      await waitFor(browser, `state.token===null && !document.getElementById('login').hidden
        && document.getElementById('console').hidden && localStorage.getItem('pandora.admin.token')===null`));

    await ev(`localStorage.setItem('pandora.admin.token', ${js(fixture.founderAppToken)})`);
    await browser.send('Page.reload', {ignoreCache: true});
    check('a founder application session cannot restore the PC console or its import tab',
      await waitFor(browser, `typeof state!=='undefined' && state.token===null
        && localStorage.getItem('pandora.admin.token')===null
        && !document.getElementById('login').hidden && document.getElementById('console').hidden`, 20000));

    await ev(`document.getElementById('loginType').value='employee';
      document.getElementById('loginType').onchange();
      document.getElementById('accountName').value=${js(fixture.hrPhone)};
      document.getElementById('password').value=${js(fixture.password)};
      document.getElementById('loginButton').click();`);
    check('an authorized HR employee enters only the HR workspace with no import tab',
      await waitFor(browser, `state.token && state.sessionPurpose==='hr'
        && !document.getElementById('console').hidden && state.tabs.length>0`, 20000)
      && await ev(`state.tabs.every(([id]) => id.startsWith('hr-'))
        && !document.querySelector('nav [data-tab=crm-import]')
        && !state.tabs.some(([id]) => id==='crm-import')`));

    await browser.send('Page.reload', {ignoreCache: true});
    check('a refreshed HR session stays in the HR workspace without import access',
      await waitFor(browser, `state.token && state.sessionPurpose==='hr'
        && !document.getElementById('console').hidden && state.user.accountType==='employee'`, 20000)
      && await ev(`state.tabs.every(([id]) => id.startsWith('hr-'))
        && !document.querySelector('nav [data-tab=crm-import]')`));
    await ev("document.getElementById('logout').click()");
    await waitFor(browser, `state.token===null && !document.getElementById('login').hidden`);

    await ev(`localStorage.setItem('pandora.admin.token', ${js(fixture.employeeAppToken)})`);
    await browser.send('Page.reload', {ignoreCache: true});
    check('an ordinary employee application session cannot restore the PC console',
      await waitFor(browser, `typeof state!=='undefined' && state.token===null
        && localStorage.getItem('pandora.admin.token')===null
        && !document.getElementById('login').hidden && document.getElementById('console').hidden`, 20000));
    check('after the rejected session restore the login screen still offers only admin and HR',
      await ev(`Array.from(document.getElementById('loginType').options).map(option=>option.value).join(',')==='admin,employee'`));

    report.screenshots = shots;
    report.passed = report.checks.length;
    writeReport();
    console.log(`PASS ${report.checks.length} browser checks`);
  } catch (error) {
    report.error = String(error && error.stack ? error.stack : error);
    report.browserErrors = browser.errors;
    try { writeReport(); } catch (ignored) {}
    console.error('BROWSER CHECK FAILED:', error);
    if (browser.errors.length) console.error('BROWSER ERRORS:', JSON.stringify(browser.errors));
    process.exitCode = 1;
  } finally {
    browser.kill();
  }
})();
