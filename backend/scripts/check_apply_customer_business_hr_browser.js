"use strict";
// Real Chrome acceptance for the PC HR login split and administrator HR-access tab.
const {openBrowser, waitFor} = require("./browser_fixture");
const fixture = JSON.parse(process.env.PANDORA_CUSTOMER_HR_BROWSER || "{}");

(async () => {
  const browser = await openBrowser(fixture.base + "/admin.html", {width: 1280, height: 900, mobile: false});
  const evaluate = browser.evaluate;
  const check = (name, condition, evidence) => {
    console.log((condition ? "PASS  " : "FAIL  ") + name + (condition ? "" : " -> " + JSON.stringify(evidence)));
    if (!condition) throw new Error(name);
  };
  try {
    await waitFor(browser, "typeof login==='function'");
    check("same PC login entry distinguishes administrator and employee HR without fallback",
      await evaluate(`Array.from(document.getElementById('loginType').options).map(o=>o.value).join(',')==='admin,employee'
        && document.getElementById('loginType').value==='admin'`));

    await evaluate(`document.getElementById('accountName').value=${JSON.stringify(fixture.adminIdentifier)};
      document.getElementById('password').value=${JSON.stringify(fixture.password)};
      document.getElementById('loginButton').click();`);
    check("administrator keeps the original console and sees the HR access entry",
      await waitFor(browser, "!document.getElementById('console').hidden && state.sessionPurpose==='app' && state.tabs.some(([id])=>id==='hr-access') && state.employeeTotal>0", 20000));
    check("administrator console has no customer-business module",
      await evaluate("!state.tabs.some(([id])=>id==='business') && !document.querySelector('nav [data-tab=\"business\"]')"));

    await evaluate("document.querySelector('[data-tab=hr-access]').click()");
    check("administrator HR access page lists employees and the grant state",
      await waitFor(browser, "state.hrAccess && state.hrAccess.employees.length>0 && document.querySelectorAll('#hrAccessRows tr').length>0"));
    check("the granted HR employee is marked in the administrator page",
      await evaluate(`document.querySelector('#hrAccessRows').textContent.includes(${JSON.stringify(fixture.hrName)})`));

    await evaluate("document.getElementById('logout').click()");
    check("administrator logout returns to the same login entry",
      await waitFor(browser, "!document.getElementById('login').hidden && document.getElementById('loginType').value==='admin'"));
    await evaluate(`document.getElementById('loginType').value='employee';
      document.getElementById('loginType').onchange();
      document.getElementById('accountName').value=${JSON.stringify(fixture.hrPhone)};
      document.getElementById('password').value=${JSON.stringify(fixture.password)};
      document.getElementById('loginButton').click();`);
    check("employee HR login enters only the HR workspace",
      await waitFor(browser, "!document.getElementById('console').hidden && state.sessionPurpose==='hr' && state.hrEmployees.length>0", 20000));
    check("HR login loads no administrator data",
      await evaluate("state.structure===null && state.employees.length===0 && state.employeeTotal===0"));
    check("HR navigation has no administrator or customer-business tabs",
      await evaluate(`!document.querySelector('nav [data-tab="employees"]')
        && !document.querySelector('nav [data-tab="organization"]')
        && !document.querySelector('nav [data-tab="business"]')
        && state.tabs.every(([id])=>id.startsWith('hr-'))`));
    check("HR employee directory is visible with no login phone or identity number",
      await evaluate(`document.querySelector('#hrRows').textContent.includes(${JSON.stringify(fixture.hrName)})
        && !document.querySelector('#tab-hr-employees').textContent.includes('139')`));

    await evaluate(`(()=>{const row=Array.from(document.querySelectorAll('#hrRows tr'))
      .find(r=>r.textContent.includes(${JSON.stringify(fixture.hrName)}));row.querySelector('[data-hr-open]').click()})()`);
    check("HR opens the employee file without expanding identity access",
      await waitFor(browser, "state.hrEmployee && document.getElementById('tab-hr-employee').classList.contains('active')")
      && await evaluate("!!document.getElementById('hrDuties') && !('phone' in state.hrEmployee) && !('idCardNo' in state.hrEmployee)"));
    await evaluate(`document.getElementById('hrDuties').value='浏览器验收职责';
      document.getElementById('hrDutiesSave').click();`);
    check("HR saves supplementary duties from the browser",
      await waitFor(browser, "state.hrEmployee && state.hrEmployee.duties==='浏览器验收职责'"));

    await evaluate(`document.getElementById('hrContractCode').value='浏览器合同';
      document.getElementById('hrContractStart').value=${JSON.stringify(fixture.start)};
      document.getElementById('hrContractEnd').value=${JSON.stringify(fixture.end)};
      document.getElementById('hrContractCreate').click();`);
    check("HR registers a contract from the browser and reads it back",
      await waitFor(browser, "state.hrContracts.some(c=>c.contractCode==='浏览器合同')"));
    check("HR contract records expose no file content in the page state",
      await evaluate("!('content' in (state.hrContracts[0]||{}))"));

    await evaluate("document.querySelector('[data-tab=hr-expiry]').click()");
    check("HR expiry page renders the company-date contract reminders",
      await waitFor(browser, "document.querySelectorAll('#hrExpiryRows tr').length>0")
      && await evaluate("document.getElementById('hrExpiryRows').textContent.includes('浏览器合同')"));
    check("HR navigation never exposes the customer-business entry",
      await evaluate("!document.body.textContent.includes('客户与业务')"));

    await evaluate("document.getElementById('logout').click()");
    await waitFor(browser, "!document.getElementById('login').hidden");
    await evaluate(`document.getElementById('loginType').value='admin';
      document.getElementById('loginType').onchange();
      document.getElementById('accountName').value=${JSON.stringify(fixture.adminIdentifier)};
      document.getElementById('password').value=${JSON.stringify(fixture.password)};
      document.getElementById('loginButton').click();`);
    check("administrator can return after an HR session",
      await waitFor(browser, "!document.getElementById('console').hidden && state.sessionPurpose==='app' && state.tabs.some(([id])=>id==='employees')", 20000));
    check("switching identities removes the HR employee page from the visible console",
      await evaluate("!document.getElementById('tab-hr-employee').classList.contains('active') && !state.hrEmployee"));
    if (browser.errors.length) throw new Error(browser.errors.join('\n'));
  } finally {
    browser.kill();
  }
})().catch((error) => {
  console.error(error && error.stack || error);
  process.exit(1);
});
