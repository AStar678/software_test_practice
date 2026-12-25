"use strict";
// Real Chrome acceptance for the PC HR login split and administrator HR-access tab.
const {openBrowser, waitFor, sleep} = require("./browser_fixture");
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
    check("HR login loads no administrator directory or management tabs",
      await evaluate("state.employees.length===0 && state.employeeTotal===0 && !state.tabs.some(([id])=>id==='employees')"));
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

    await evaluate(`window.confirm=()=>true;window.__setPdfFile=(id,name)=>{const raw=atob(${JSON.stringify(fixture.pdfBase64)});const bytes=Uint8Array.from(raw,c=>c.charCodeAt(0));const file=new File([bytes],name,{type:'application/pdf'});const dt=new DataTransfer();dt.items.add(file);const input=document.getElementById(id);input.files=dt.files;input.dispatchEvent(new Event('change',{bubbles:true}));return true}`);
    await evaluate(`$('registerContract').click();document.getElementById('hrContractCode').value='浏览器合同';
      document.getElementById('hrContractStart').value=${JSON.stringify(fixture.start)};
      document.getElementById('hrContractEnd').value=${JSON.stringify(fixture.end)};
      document.getElementById('hrContractSigned').checked=true;
      window.__setPdfFile('hrContractFile','browser-contract.pdf');$('hrContractSigned').checked=true;true`);
    await evaluate(`document.getElementById('hrContractCreate').click();`);
    check("HR registers a contract from the browser and reads it back",
      await waitFor(browser, "state.hrContracts.some(c=>c.contractCode==='浏览器合同')"));
    check("HR contract records expose no file content in the page state",
      await evaluate("!('content' in (state.hrContracts[0]||{}))"));

    // ---- Concurrent employee files: delayed first response, bound writes, and leaving the file.
    const employeeA = fixture.hrId, employeeB = fixture.otherId;
    await evaluate(`(async()=>{
      const raw=atob(${JSON.stringify(fixture.pdfBase64)}),bytes=Uint8Array.from(raw,c=>c.charCodeAt(0));
      const form=new FormData();
      form.append('payload',new Blob([JSON.stringify({contractCode:'乙员工合同',startDate:${JSON.stringify(fixture.start)},endDate:${JSON.stringify(fixture.end)},signedConfirmed:true})],{type:'application/json'}));
      form.append('file',new File([bytes],'second.pdf',{type:'application/pdf'}));
      const response=await fetch('/api/v1/hr/employees/'+${JSON.stringify(employeeB)}+'/contracts',{method:'POST',headers:{Authorization:'Bearer '+state.token,'Idempotency-Key':newKey()},body:form});
      if(!response.ok)throw new Error(await response.text());
      window.__rawFetch=window.__rawFetch||window.fetch.bind(window);
      window.__hrGate={match:'/api/v1/hr/employees/'+${JSON.stringify(employeeA)},open:false,pending:0,held:[],seen:[]};
      window.fetch=(input,init)=>{
        const url=typeof input==='string'?input:(input&&input.url)||'';
        window.__hrGate.seen.push(url);
        if(window.__hrGate.open && url.includes(window.__hrGate.match)){
          window.__hrGate.pending++;
          return new Promise((resolve,reject)=>{window.__hrGate.held.push(()=>window.__rawFetch(input,init).then(resolve,reject));});
        }
        return window.__rawFetch(input,init);
      };
    })()`);
    await evaluate(`(()=>{window.__hrGate.open=true;window.__hrGate.pending=0;
      openHrEmployee(${JSON.stringify(employeeA)});return true})()`);
    const heldState = await evaluate(`JSON.stringify({pending:window.__hrGate.pending,open:window.__hrGate.open,
      match:window.__hrGate.match,wrapped:String(window.fetch).includes('__hrGate'),employee:${JSON.stringify(employeeA)}})`);
    check("the first employee profile and contract reads stay pending",
      await waitFor(browser, "window.__hrGate.pending>=2"), heldState);
    await evaluate(`(()=>{openHrEmployee(${JSON.stringify(employeeB)});return true})()`);
    check("the later employee file publishes before the first employee's slow responses",
      await waitFor(browser, `state.hrEmployee && state.hrEmployeeId===${JSON.stringify(employeeB)}
        && state.hrEmployee.displayName===${JSON.stringify(fixture.otherName)}`));
    await evaluate("window.__hrGate.open=false;window.__hrGate.held.splice(0).forEach(fn=>fn());true");
    await sleep(800);
    check("the released first employee responses cannot replace the displayed second employee",
      await evaluate(`state.hrEmployeeId===${JSON.stringify(employeeB)}
        && state.hrEmployee.displayName===${JSON.stringify(fixture.otherName)}
        && state.hrContracts.some(c=>c.contractCode==='乙员工合同')
        && !state.hrContracts.some(c=>c.contractCode==='浏览器合同')`));

    await evaluate(`document.getElementById('hrDuties').value='乙员工职责';
      document.getElementById('hrDutiesSave').click();`);
    check("the duty save only targets the displayed second employee",
      await waitFor(browser, `state.hrEmployeeId===${JSON.stringify(employeeB)} && state.hrEmployee.duties==='乙员工职责'`));
    check("the first employee duties stay unchanged after the second employee save",
      await evaluate(`(async()=>{const r=await api('GET','/api/v1/hr/employees/'+${JSON.stringify(employeeA)});
        return r.body.duties==='浏览器验收职责'})()`));

    check("the HR file displays the selected employee's position as read-only",
      await evaluate(`state.hrEmployeeId===${JSON.stringify(employeeB)}
        && state.hrEmployee.positionName
        && document.getElementById('hrEmployeeBody').textContent.includes(state.hrEmployee.positionName)
        && !document.getElementById('hrEmployeePosition') && !document.getElementById('hrPositionSave')`));
    check("the retired HR position endpoint rejects writes without modifying either employee",
      await evaluate(`(async()=>{
        const paths=[${JSON.stringify(employeeA)},${JSON.stringify(employeeB)}].map(id=>'/api/v1/hr/employees/'+id);
        const before=await Promise.all(paths.map(path=>api('GET',path)));
        try {
          await api('PATCH',paths[1]+'/position',{positionId:${JSON.stringify(fixture.secondPositionId)}},{key:newKey()});
          return false;
        } catch(error) {
          if(error.status!==410 || error.code!=='HR_POSITION_READ_ONLY')return false;
        }
        const after=await Promise.all(paths.map(path=>api('GET',path)));
        return after.every((result,i)=>result.body.positionId===before[i].body.positionId);
      })()`));

    check("archive starts collapsed with an employee-bound renewal",await evaluate(`$('hrContractForm').hidden && !$('hrContractRenewal') && !!document.querySelector('[data-renew]')`));
    await evaluate(`document.querySelector('[data-renew]').click();true`);
    check("renewal starts tomorrow after expiry",await evaluate(`Date.parse($('hrContractStart').value)-Date.parse(state.hrContracts[0].effectiveEndDate)===86400000`));
    await evaluate(`$('hrContractStart').stepUp(2);updateGap();true`);
    check("gap counts uncovered dates",await evaluate(`$('hrContractGap').textContent.includes('2 天')`));
    await evaluate(`window.__setPdfFile('hrContractFile','draft.pdf');$('hrContractCancel').click();true`);
    check("cancel clears file and recognition",await evaluate(`!$('hrContractFile').files.length&&!state.hrContractPreview&&$('hrContractForm').hidden`));
    await evaluate(`document.querySelector('[data-renew]').click();
      $('hrContractCode').value='乙员工追加合同';
      window.__setPdfFile('hrContractFile','second-extra.pdf');
      $('hrContractSigned').checked=true;
      window.savedPost=multipartPost;
      multipartPost=async()=>{throw Object.assign(new Error('前件不可续签，请刷新并核对合同状态和期限冲突'),{status:400})};
      $('hrContractCreate').click();true`);
    check("concurrent submission gives an actionable error",await waitFor(browser,"$('hrContractError').textContent.includes('刷新')"));
    await evaluate("multipartPost=window.savedPost;true");
    await evaluate(`document.getElementById('hrContractCreate').click();`);
    check("the contract save only targets the displayed second employee",
      await waitFor(browser, "state.hrContracts.some(c=>c.contractCode==='乙员工追加合同')"));
    check("renewal archive shows business references and both downloads",await evaluate(`
        !$('hrContracts').textContent.includes(state.hrContracts[0].id) &&
        $('hrContracts').textContent.includes('已连续续签') && document.querySelectorAll('[data-hr-download]').length===2`));
    check("expired contract remains accessible and overlapping history is flagged",await evaluate(`(()=>{
        const saved=state.hrContracts;
        state.hrContracts=[{...saved[0],status:'已到期',renewalStart:'2030-01-01'}];renderHrContracts();
        const expired=$('hrContracts').innerText.includes('最近到期')&&!!document.querySelector('[data-renew]');
        state.hrContracts=saved.map(c=>({...c,status:'生效中',conflicts:['重叠，请核对'],renewalStart:null}));renderHrContracts();
        const conflict=$('hrContracts').innerText.includes('待核对')&&!document.querySelector('[data-renew]');
        state.hrContracts=saved;renderHrContracts();return expired&&conflict;
      })()`));
    check("the first employee does not receive the second employee contract",
      await evaluate(`(async()=>{const r=await api('GET','/api/v1/hr/employees/'+${JSON.stringify(employeeA)}+'/contracts');
        return !(r.body.items||[]).some(c=>c.contractCode==='乙员工追加合同')})()`));

    await evaluate(`(()=>{window.__hrGate.open=true;window.__hrGate.pending=0;
      openHrEmployee(${JSON.stringify(employeeA)});return true})()`);
    check("the first employee file is pending before leaving the page",
      await waitFor(browser, "window.__hrGate.pending>=2"));
    await evaluate("document.getElementById('hrBack').click()");
    check("leaving the employee file returns to the list immediately",
      await waitFor(browser, "state.activeTab==='hr-employees' && !state.hrEmployee"));
    await evaluate("window.__hrGate.open=false;window.__hrGate.held.splice(0).forEach(fn=>fn());true");
    await sleep(800);
    check("late responses cannot reopen the employee file after leaving",
      await evaluate("state.activeTab==='hr-employees' && !state.hrEmployee && !document.getElementById('tab-hr-employee').classList.contains('active')"));

    await evaluate(`(()=>{window.__hrGate.open=true;window.__hrGate.pending=0;
      openHrEmployee(${JSON.stringify(employeeB)});return true})()`);
    await waitFor(browser, "window.__hrGate.pending>=2");
    await evaluate("document.querySelector('[data-tab=hr-expiry]').click()");
    await evaluate("window.__hrGate.open=false;window.__hrGate.held.splice(0).forEach(fn=>fn());true");
    await sleep(800);
    check("late responses cannot leave another HR page for the employee file",
      await evaluate("state.activeTab==='hr-expiry' && !state.hrEmployee && !document.getElementById('tab-hr-employee').classList.contains('active')"));

    // ---- A late save must not reinitialize a later reopening of the same employee.
    await evaluate(`(async()=>{
      await openHrEmployee(${JSON.stringify(employeeA)});
      window.__saveGate={url:'/api/v1/hr/employees/'+${JSON.stringify(employeeA)},open:false,held:[]};
      window.__saveFetch=window.fetch;
      window.fetch=(input,init)=>{
        const url=typeof input==='string'?input:(input&&input.url)||'';
        const method=((init&&init.method)||'GET').toUpperCase();
        if(window.__saveGate.open && method==='PATCH' && url.includes(window.__saveGate.url)){
          return new Promise((resolve,reject)=>{window.__saveGate.held.push(()=>window.__saveFetch(input,init).then(resolve,reject));});
        }
        return window.__saveFetch(input,init);
      };
    })()`);
    check("the same employee file is open before the delayed save",
      await waitFor(browser, `state.hrEmployeeId===${JSON.stringify(employeeA)}
        && document.getElementById('tab-hr-employee').classList.contains('active')`));
    await evaluate(`(()=>{window.__saveGate.open=true;window.__saveGate.held=[];
      document.getElementById('hrDuties').value='迟到完成的旧职责';
      document.getElementById('hrDutiesSave').click();return true})()`);
    check("the duty save response is held while the form is reopened",
      await waitFor(browser, "window.__saveGate.held.length===1"));
    await evaluate("document.getElementById('hrBack').click()");
    check("the employee file is left while the save is still pending",
      await waitFor(browser, "state.activeTab==='hr-employees' && !state.hrEmployee"));
    await evaluate(`(()=>{openHrEmployee(${JSON.stringify(employeeA)});return true})()`);
    check("the same employee file is reopened before the save completes",
      await waitFor(browser, `state.hrEmployeeId===${JSON.stringify(employeeA)}
        && state.hrEmployee && document.getElementById('tab-hr-employee').classList.contains('active')`));
    await evaluate(`document.getElementById('hrDuties').value='重新打开后的新草稿';
      document.getElementById('hrContractCode').value='新合同草稿';true`);
    await evaluate("window.__saveGate.open=false;window.__saveGate.held.splice(0).forEach(fn=>fn());true");
    await sleep(800);
    check("a late save completion keeps the reopened form drafts intact",
      await evaluate(`state.hrEmployeeId===${JSON.stringify(employeeA)}
        && document.getElementById('hrDuties').value==='重新打开后的新草稿'
        && document.getElementById('hrContractCode').value==='新合同草稿'`));
    check("the held save completed on the server without replacing the reopened view",
      await evaluate(`(async()=>{const r=await api('GET','/api/v1/hr/employees/'+${JSON.stringify(employeeA)});
        return r.body.duties==='迟到完成的旧职责' && document.getElementById('hrDuties').value==='重新打开后的新草稿'})()`));

    // ---- Register correction and amendment materials through the archive UI.
    await evaluate(`openHrEmployee(${JSON.stringify(employeeA)});true`);
    await waitFor(browser, `state.hrEmployeeId===${JSON.stringify(employeeA)} && state.hrContracts.some(c=>c.contractCode==='浏览器合同')`);
    await evaluate(`(()=>{const c=state.hrContracts.find(c=>c.contractCode==='浏览器合同');
      document.querySelector('[data-hr-correction="'+c.id+'"]').click();return true})()`);
    await waitFor(browser, "document.getElementById('contractCorrectionDialog').open");
    await evaluate(`document.getElementById('contractCorrectionReason').value='浏览器登记更正';
      document.getElementById('contractCorrectionCode').value='浏览器合同A';
      document.getElementById('contractCorrectionSave').click();`);
    check("HR registration correction is saved and visible in the archive",
      await waitFor(browser, "!document.getElementById('contractCorrectionDialog').open && state.hrContracts.some(c=>c.contractCode==='浏览器合同A')"));
    await evaluate(`(()=>{const c=state.hrContracts.find(c=>c.contractCode==='浏览器合同A');
      document.querySelector('[data-hr-material="'+c.id+'"]').click();return true})()`);
    await waitFor(browser, "document.getElementById('contractMaterialDialog').open");
    await evaluate(`document.getElementById('contractMaterialType').value='amendment';
      document.getElementById('contractMaterialEffective').value=${JSON.stringify(fixture.start)};
      document.getElementById('contractMaterialReason').value='浏览器期限变更';
      document.getElementById('contractMaterialEnd').value=${JSON.stringify(fixture.end)};
      window.__setPdfFile('contractMaterialFile','browser-amendment.pdf');true`);
    await evaluate("document.getElementById('contractMaterialSave').click()");
    check("HR amendment material is archived with an effective term",
      await waitFor(browser, "!document.getElementById('contractMaterialDialog').open && (state.hrContracts.find(c=>c.contractCode==='浏览器合同A')?.attachments||[]).length>=2 && (state.hrContracts.find(c=>c.contractCode==='浏览器合同A')?.terms||[]).length>=1"));

    await evaluate("document.querySelector('[data-tab=hr-expiry]').click()");
    check("HR expiry page renders the company-date contract reminders",
      await waitFor(browser, "document.querySelectorAll('#hrExpiryRows tr').length>0")
      && await evaluate("document.getElementById('hrExpiryRows').textContent.includes('浏览器合同')"));
    check("HR navigation never exposes the customer-business entry",
      await evaluate("!document.body.textContent.includes('客户与业务')"));

    // ---- DOCX template recognition, conflict replacement, ordered onboarding and archive terms.
    await evaluate(`window.__setDocxFile=(id,name)=>{const raw=atob(${JSON.stringify(fixture.docxBase64)});const bytes=Uint8Array.from(raw,c=>c.charCodeAt(0));const file=new File([bytes],name,{type:'application/vnd.openxmlformats-officedocument.wordprocessingml.document'});const dt=new DataTransfer();dt.items.add(file);const input=document.getElementById(id);input.files=dt.files;input.dispatchEvent(new Event('change',{bubbles:true}));return true}`);
    check("HR archive shows an explicit unset marker for legacy PDF contract terms",
      await evaluate("document.getElementById('hrContracts').textContent.includes('补充条款') && document.getElementById('hrContracts').textContent.includes('未设置')"));
    await evaluate("document.getElementById('hrNew').click();true");
    check("onboarding dialog puts DOCX template and upload recognition before employee fields",
      await waitFor(browser, "document.getElementById('onboardingDialog').open")
      && await evaluate("!!(document.getElementById('oContractTemplate').compareDocumentPosition(document.getElementById('oDisplayName')) & Node.DOCUMENT_POSITION_FOLLOWING)"));
    await evaluate(`document.getElementById('oRegularSalary').value='冲突工资';
      window.__setDocxFile('oContractFile','劳动合同识别示例.docx');
      document.getElementById('oContractPreview').click();true`);
    check("DOCX recognition reports a field conflict without overwriting the entered value",
      await waitFor(browser, "document.getElementById('oContractStatus').textContent.includes('正式工资')"));
    check("conflicting DOCX recognition leaves the manually entered salary visible",
      await evaluate("document.getElementById('oRegularSalary').value==='冲突工资'"));
    await evaluate(`document.getElementById('oRegularSalary').value='';
      document.getElementById('oContractSigned').checked=true;
      window.__setDocxFile('oContractFile','replacement.docx');true`);
    check("replacing a previewed file clears old recognition and signed confirmation",
      await waitFor(browser, "document.getElementById('oContractStatus').textContent.includes('已更换合同文件') && !document.getElementById('oContractSigned').checked"));
    await evaluate(`window.__setDocxFile('oContractFile','劳动合同识别示例.docx');
      document.getElementById('oContractPreview').click();true`);
    check("DOCX recognition prefills employee and supplemental contract terms",
      await waitFor(browser, "document.getElementById('oContractStatus').textContent.includes('合同字段已识别')")
      && await evaluate("document.getElementById('oDisplayName').value==='林晓岚' && document.getElementById('oRegularSalary').value==='正式工资为人民币10000元/月。' && document.getElementById('oWorkLocation').value==='北京市朝阳区示例路88号' && document.getElementById('oSigningDate').value==='2026-11-28'"));
    await evaluate(`document.getElementById('oDepartment').value=${JSON.stringify(fixture.departmentId)};
      document.getElementById('oDepartment').onchange();
      document.getElementById('oTeam').value=${JSON.stringify(fixture.teamId)};
      document.getElementById('oPosition').value=${JSON.stringify(fixture.positionId)};
      document.getElementById('oContractSigned').checked=true;
      document.getElementById('onboardingSave').click();true`);
    check("browser onboarding with the delivered DOCX creates the employee and contract",
      await waitFor(browser, "!document.getElementById('onboardingDialog').open && state.hrEmployees.some(e=>e.displayName==='林晓岚')", 30000));
    check("successful onboarding clears entered data, file selection and preview",
      await evaluate("document.getElementById('oDisplayName').value==='' && document.getElementById('oPhone').value==='' && document.getElementById('oIdCard').value==='' && document.getElementById('oRegularSalary').value==='' && document.getElementById('oContractCode').value==='' && document.getElementById('oContractFile').files.length===0 && !document.getElementById('oContractSigned').checked && state.onboardingPreview===null && document.getElementById('onboardingError').textContent===''"));
    await evaluate("reloadHrPersonnel()");
    await waitFor(browser, "document.querySelector('#hrRows').textContent.includes('林晓岚')");
    await evaluate(`(()=>{const row=Array.from(document.querySelectorAll('#hrRows tr')).find(r=>r.textContent.includes('林晓岚'));row.querySelector('[data-hr-open]').click();return true})()`);
    check("HR archive displays the DOCX contract terms after onboarding",
      await waitFor(browser, "state.hrContracts.some(c=>c.contractCode==='DEMO-LC-2026-001')")
      && await evaluate("document.getElementById('hrContracts').textContent.includes('正式工资为人民币10000元/月。') && document.getElementById('hrContracts').textContent.includes('北京市朝阳区示例路88号') && document.getElementById('hrContracts').textContent.includes('2026-11-28')"));

    await evaluate(`document.querySelector('[data-renew]').click();window.__setDocxFile('hrContractFile','renew.docx');$('hrContractPreview').click();true`);
    check("renewal recognizes the DOCX independently",await waitFor(browser,"!!state.hrContractPreview&&!!$('hrRegularSalary').value"));
    await evaluate(`multipartPost=()=>new Promise(resolve=>window.resumePreview=resolve);previewHrContract();openHrEmployee(${JSON.stringify(employeeB)});true`);
    await waitFor(browser,`state.hrEmployeeId===${JSON.stringify(employeeB)}`);
    await evaluate(`window.resumePreview({body:{fields:{regularSalary:'late'}}});multipartPost=window.savedPost;true`);
    check("late preview cannot populate another employee",await evaluate("!state.hrContractPreview&&!$('hrRegularSalary').value&&!$('hrContractFile').files.length"));
    for (const [mode, employee] of Object.entries(fixture.archiveEmployees)) {
      await evaluate(`openHrEmployee(${JSON.stringify(employee)})`);
      check(mode+' starts without an archive',await evaluate("!!$('registerContract')"));
      if(mode==='renewal'){
        await evaluate(`$('registerContract').click();
          window.__setPdfFile('hrContractFile','prior.pdf');
          $('hrContractCode').value='prior';
          $('hrContractStart').value='2025-01-01';
          $('hrContractEnd').value='2026-11-30';
          $('hrContractSigned').checked=true;
          createHrContract()`);
        check('PDF manual predecessor saved',await evaluate("!!document.querySelector('[data-renew]')"));
      }
      await evaluate(`document.querySelector('#registerContract,[data-renew]').click();
        window.__setDocxFile('hrContractFile','signed.docx');
        previewHrContract()`);
      check(mode+' previews DOCX',await evaluate("!!state.hrContractPreview&&!!$('hrRegularSalary').value"));
      await evaluate(`window.archivePosts=0;
        multipartPost=(...args)=>{window.archivePosts++;return window.savedPost(...args)};true`);
      for(const [field,wrong,label] of [['hrContractCode','wrong','合同编号'],
          ['hrContractEnd','2029-12-01','合同截止日'],['hrRegularSalary','private-draft','正式工资']]){
        check(mode+' blocks edited '+field+' before upload',await evaluate(`(()=>{
          const input=$('${field}'), original=input.value;
          input.value='${wrong}';
          $('hrContractSigned').checked=true;
          $('hrContractCreate').click();
          const message=$('hrContractError').innerText;
          input.value=original;
          return message.includes('${label}')&&!message.includes('private-draft')&&window.archivePosts===0;
        })()`));
      }
      await evaluate("multipartPost=window.savedPost;$('hrContractSigned').checked=true;createHrContract()");
      check(mode+' saves corrected DOCX once',await evaluate(`
        $('hrContractForm').hidden && state.hrContracts.length===${mode==='renewal'?2:1} &&
        state.hrContracts.some(c=>c.contractCode==='DEMO-LC-2026-001'&&c.attachments.length===1)`));
    }
    await evaluate(`exitAdminSession({status:403,epoch:state.epoch});true`);
    check("revocation removes details",await evaluate("!state.hrEmployee&&!$('hrContracts').textContent&&!state.hrContractPreview"));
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
