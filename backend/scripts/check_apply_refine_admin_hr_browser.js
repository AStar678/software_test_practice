'use strict';
const {openBrowser,waitFor,sleep}=require('./browser_fixture');
const assert=require('assert/strict');

async function main(){
  const browser=await openBrowser(process.env.HR_BROWSER_URL||'http://127.0.0.1:8765/admin.html',{width:1280,height:900,mobile:false});
  const ev=browser.evaluate;
  try{
    assert(await waitFor(browser,"!!document.getElementById('hrSmsScan')"));
    await ev(`(()=>{
      state.token='token-one';state.epoch=1;state.user={role:'employee',displayName:'人事'};state.sessionPurpose='hr';
      state.structure={departments:[],teams:[],positions:[],placements:[],expectedEmployees:[],employees:[],organization:{name:'测试公司',founderEmployeeId:null}};
      document.getElementById('login').hidden=true;document.getElementById('console').hidden=false;
      state.tabs=HR_TABS;renderTabs();
      window.__calls=[];window.__pending=[];window.__detail=0;window.__readStatus=500;
      window.__reviewName='王一';
      window.fetch=(url,opts={})=>{
        const path=String(url);window.__calls.push({path,body:opts.body||''});
        const respond=(body,status=200)=>Promise.resolve(new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}}));
        if(path.includes('/employees/search')&&state.sessionPurpose==='hr')return new Promise(resolve=>window.__pending.push({resolve,respond}));
        if(path.includes('/contracts/')&&path.endsWith('/preview'))return respond({confirmationId:'review',enabled:true,candidates:1,ready:1,
          scope:[{displayName:window.__reviewName,recipientName:window.__reviewName,contractCode:'合同-01',endDate:'2026-12-22',relationship:'员工本人',ready:true}]});
        if(path.includes('/contracts/sms/scan'))return respond({queued:1,enabled:true});
        if(path.includes('/contracts/expiry'))return respond({warningDays:path.includes('days=0')?0:17,
          items:[{employeeId:'emp',displayName:'合同员工',contractCode:'合同-01',startDate:'2026-01-01',
            endDate:'2027-01-11',effectiveEndDate:'2026-12-22',daysLeft:5,expiryStatus:'expiring'}]});
        if(path.includes('/organization-plans')&&opts.method==='POST')return window.__planMode==='conflict'?respond({code:'VERSION_CONFLICT',message:'版本已变化'},412):respond({saved:true});
        if(path.endsWith('/admin/organization')&&opts.method==='GET')return window.__readStatus===200?
          respond({...state.structure,rowVersion:4,constraints:{formalWritesReady:true}}):respond({code:'TEMPORARY_ERROR',message:'读取失败'},window.__readStatus);
        if(path.endsWith('/admin/company'))return respond({items:[],limit:20});
        if(path.includes('/admin/employees/emp')&&opts.method==='GET')return respond({displayName:'原姓名',loginPhone:'13800000001',idCardNo:'',hireDate:'2024-01-01',rowVersion:1});
        if(path.includes('/admin/employees/emp')&&opts.method==='PATCH')return respond({saved:true});
        if(path.includes('/hr/employees/')){window.__detail++;return respond({items:[]});}
        return respond({items:[],total:0});
      };
      return true;
    })()`);
    await ev('(loadHrEmployees(),loadHrEmployees(),true)');
    assert(await waitFor(browser,'window.__pending.length===2'));
    await ev(`window.__pending[1].resolve(window.__pending[1].respond({items:[{id:'new',displayName:'张三',active:true}],total:1}));true`);
    assert(await waitFor(browser,"document.getElementById('hrRows').textContent.includes('张三')"));
    await ev(`window.__pending[0].resolve(window.__pending[0].respond({items:[{id:'old',displayName:'张',active:true}],total:1}));true`);
    await sleep(100);
    assert(await ev("document.getElementById('hrRows').textContent.includes('张三')&&!document.getElementById('hrRows').textContent.includes('old')"));
    await ev('(loadHrEmployees(),loadHrEmployees(),true)');
    assert(await waitFor(browser,'window.__pending.length===4'));
    await ev(`window.__pending[3].resolve(window.__pending[3].respond({items:[{id:'latest',displayName:'当前结果',active:true}],total:1}));true`);
    assert(await waitFor(browser,"document.getElementById('hrRows').textContent.includes('当前结果')"));
    await ev(`window.__pending[2].resolve(window.__pending[2].respond({message:'旧错误'},500));true`);
    await sleep(100);
    assert(await ev("document.getElementById('hrRows').textContent.includes('当前结果')&&document.getElementById('hrHint').className==='muted'"));
    const oldButton=await ev(`window.__oldButton=document.querySelector('[data-hr-open]');document.getElementById('hrQuery').value='新条件';document.getElementById('hrQuery').dispatchEvent(new Event('input'));window.__oldButton.click();window.__detail`);
    assert.equal(oldButton,0);
    await ev(`clearTimeout(hrLoadTimer);loadHrEmployees();true`);
    assert(await waitFor(browser,'window.__pending.length===5'));
    await ev(`state.epoch++;state.token='token-two';window.__pending[4].resolve(window.__pending[4].respond({items:[{id:'other',displayName:'旧账号',active:true}],total:1}));true`);
    await sleep(100);
    assert(await ev("!document.getElementById('hrRows').textContent.includes('旧账号')"));
    await ev(`document.querySelector('[data-tab="hr-expiry"]').click();true`);
    assert(await ev("!document.querySelector('[id^=hrFeishu]')"));
    assert(await waitFor(browser,"$('hrExpiryRows').textContent.includes('合同员工')"));
    assert.equal(await ev("window.__calls.find(c=>c.path.includes('/contracts/expiry')).path"),'/api/v1/hr/contracts/expiry');
    assert.equal(await ev("$('hrExpiryDays').value"),'17');
    assert(await ev("$('hrExpiryRows').textContent.includes('2026-12-22')&&$('hrExpiryRows').textContent.includes('5 天')&&!$('hrExpiryRows').textContent.includes('2027-01-11')"));
    await ev("$('hrExpiryDays').value='0';$('hrExpiryRefresh').click();true");
    assert(await waitFor(browser,"window.__calls.some(c=>c.path.endsWith('/contracts/expiry?days=0'))"));
    for(const [id,channel] of [['hrSmsScan','sms']]){
      for(const name of ['王一','王二']){
        await ev(`window.__reviewName='${name}';$('${id}').click();true`);
        assert(await waitFor(browser,`$('messageDialog').open&&$('messageText').textContent.includes('${name}')`));
        assert(await ev("$('messageText').textContent.includes('候选 1 人次')&&$('messageText').textContent.includes('合同-01')"));
        await ev("$('messageCancel').click();true");
        assert(await waitFor(browser,`!$('${id}').disabled`));
      }
      assert.equal(await ev(`window.__calls.filter(c=>c.path.includes('/contracts/${channel}/scan')).length`),0);
    }
    assert(await ev("!window.__calls.some(c=>c.path.includes('/contracts/feishu'))"));
    await ev(`(()=>{
      state.sessionPurpose='app';state.token='admin-token';state.epoch++;
      state.structure={departments:[],teams:[],positions:[],placements:[],expectedEmployees:[],employees:[],organization:{name:'测试公司',founderEmployeeId:null}};
      state.planDraft={reason:'',departments:[{id:'dept',name:'销售部'}],teams:[],placements:[],expectedEmployees:[]};
      state.planVersion=3;state.allEmployees=[];document.getElementById('planReason').value='组织调整';
      state.tabs=ADMIN_TABS;renderTabs();document.querySelector('[data-tab="organization"]').click();
      return true;
    })()`);
    await ev('(savePlan(),true)');
    assert(await waitFor(browser,"document.getElementById('messageDialog').open"));
    await ev("document.getElementById('messageCancel').click();true");
    await sleep(100);
    assert.equal(await ev("window.__calls.filter(c=>c.path.includes('/organization-plans')&&c.body).length"),0);
    assert(await ev("!!state.planDraft&&state.planDraft.departments[0].name==='销售部'"));
    await ev('(savePlan(),true)');
    assert(await waitFor(browser,"document.getElementById('messageDialog').open"));
    await ev("state.planDraft.departments[0].name='市场部';document.getElementById('messageAccept').click();true");
    await sleep(100);
    assert.equal(await ev("window.__calls.filter(c=>c.path.includes('/organization-plans')&&c.body).length"),0);
    assert(await ev("document.getElementById('planError').textContent.includes('重新核对')"));
    await ev("window.__planMode='conflict';savePlan();true");
    assert(await waitFor(browser,"document.getElementById('messageDialog').open"));
    await ev("document.getElementById('messageAccept').click();true");
    assert(await waitFor(browser,"document.getElementById('planError').textContent.includes('版本已变化')"));
    assert(await ev("state.planDraft.departments[0].name==='市场部'"));
    await ev("window.__planMode='success';savePlan();true");
    assert(await waitFor(browser,"document.getElementById('messageDialog').open"));
    await ev("document.getElementById('messageAccept').click();true");
    assert(await waitFor(browser,"document.getElementById('consoleOk').textContent.includes('已保存，但刷新失败')"));
    const writes=await ev("window.__calls.filter(c=>c.path.includes('/organization-plans')&&c.body).length");
    assert(await ev("$('planReadAgain').getClientRects().length>0"));
    await ev("window.__readStatus=200;$('planReadAgain').click();true");
    assert(await waitFor(browser,"$('consoleOk').textContent.includes('组织方案已保存并刷新')"));
    assert.equal(await ev("window.__calls.filter(c=>c.path.includes('/organization-plans')&&c.body).length"),writes);
    const employeeEdit=`(()=>{
      document.querySelector('[data-tab="employees"]').click();
      document.getElementById('employeeId').value='emp';
      document.getElementById('fDisplayName').value='新姓名';
      document.getElementById('fPhone').value='13800000001';
      document.getElementById('fIdCard').value='';
      document.getElementById('fHireDate').value='2024-01-01';
      document.getElementById('employeeDialog').showModal();
      saveEmployee();return true;
    })()`;
    await ev('window.__readStatus=500;true');
    await ev(employeeEdit);
    assert(await waitFor(browser,"document.getElementById('consoleOk').textContent.includes('员工资料已保存，但刷新失败')"));
    const employeeWrites=await ev("window.__calls.filter(c=>c.path.includes('/admin/employees/emp')&&c.body).length");
    assert(await ev("$('employeeRefresh').getClientRects().length>0"));
    await ev("window.__readStatus=200;$('employeeRefresh').click();true");
    assert(await waitFor(browser,"$('consoleOk').textContent.includes('员工资料已保存并刷新')"));
    assert.equal(await ev("window.__calls.filter(c=>c.path.includes('/admin/employees/emp')&&c.body).length"),employeeWrites);
    await ev('window.__readStatus=401;true');
    await ev(employeeEdit);
    assert(await waitFor(browser,"!state.token&&!$('login').hidden&&$('loginError').textContent&&$('loginSaveStatus').textContent.includes('员工资料已保存，但刷新失败')"));
    await ev(`state.token='new-admin';state.epoch++;state.sessionPurpose='app';
      $('login').hidden=true;$('console').hidden=false;
      state.structure={departments:[],teams:[],positions:[],placements:[],expectedEmployees:[],employees:[],organization:{name:'测试公司',founderEmployeeId:null}};
      state.planDraft={reason:'',departments:[{id:'dept',name:'销售部'}],teams:[],placements:[],expectedEmployees:[]};
      state.planVersion=4;$('planReason').value='组织调整';savePlan();true`);
    assert(await waitFor(browser,"$('messageDialog').open"));
    await ev("$('messageAccept').click();true");
    assert(await waitFor(browser,"!state.token&&!$('login').hidden&&$('loginError').textContent&&$('loginSaveStatus').textContent.includes('组织方案已保存，但刷新失败')"));

    // ---- Onboarding cleanup and stale preview regression (V-001).
    await ev(`(()=>{
      window.__cleanupMock={pending:false,forbidden:false,success:false,resolve:null};
      window.__cleanupSetFile=()=>{
        const input=document.getElementById('oContractFile');const dt=new DataTransfer();
        dt.items.add(new File(['pdf'],'contract.pdf',{type:'application/pdf'}));
        input.files=dt.files;input.dispatchEvent(new Event('change',{bubbles:true}));return input.files.length;
      };
      window.__cleanupState=()=>{
        state.token='cleanup-token';state.epoch=(state.epoch||0)+1;state.sessionPurpose='hr';state.user={displayName:'人事'};
        state.structure={departments:[{id:'d',name:'研发部'}],teams:[{id:'t',name:'一组',departmentId:'d'}],positions:[{id:'p',name:'工程师'}],placements:[],expectedEmployees:[],employees:[],organization:{name:'测试公司',founderEmployeeId:null}};
        $('login').hidden=true;$('console').hidden=false;state.tabs=HR_TABS;renderTabs();return true;
      };
      window.__cleanupFill=()=>{
        $('oDisplayName').value='敏感姓名';$('oPhone').value='13800000009';$('oIdCard').value='110105199203040023';
        $('oHireDate').value='2026-12-01';$('oPlacement').value='employee';
        $('oDepartment').value='d';$('oDepartment').onchange();$('oTeam').value='t';$('oPosition').value='p';
        $('oContractCode').value='CLEAN-1';$('oContractStart').value='2026-12-01';$('oContractEnd').value='2027-12-01';
        $('oRegularSalary').value='保密薪资';$('oContractSigned').checked=true;window.__cleanupSetFile();
        state.onboardingPreview={fields:{regularSalary:'保密薪资'},mediaType:'application/pdf',sha256:'hash',filled:{oRegularSalary:'保密薪资'}};
        $('oContractStatus').textContent='合同字段已识别，请核对员工资料、日期、补充条款和签署文件。';$('onboardingError').textContent='错误';return true;
      };
      window.__cleanupCleared=()=>!$('onboardingDialog').open&&!$('oDisplayName').value&&!$('oPhone').value&&!$('oIdCard').value&&!$('oHireDate').value&&!$('oRegularSalary').value&&!$('oContractCode').value&&!$('oContractFile').files.length&&!$('oContractSigned').checked&&state.onboardingPreview==null&&!$('onboardingError').textContent&&!$('oContractStatus').textContent.includes('已识别');
      window.fetch=(url,opts={})=>{
        const path=String(url),respond=(body,status=200)=>Promise.resolve(new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}}));
        if(window.__cleanupMock.pending&&path.includes('/hr/onboarding/preview'))return new Promise(resolve=>{window.__cleanupMock.resolve=(body,status=200)=>resolve(new Response(JSON.stringify(body),{status,headers:{'Content-Type':'application/json'}}));});
        if(window.__cleanupMock.forbidden&&path.includes('/hr/onboarding/preview'))return respond({code:'HR_ACCESS_REQUIRED',message:'当前账号没有人事工作区权限'},403);
        if(window.__cleanupMock.success&&path.endsWith('/hr/onboarding')&&opts.method==='POST')return respond({userId:'new-emp',employeeId:'new-emp',contractId:'new-contract',rowVersion:1},201);
        if(path.includes('/admin/organization-plans')&&opts.method==='GET')return respond({departments:[{id:'d',name:'研发部'}],teams:[{id:'t',name:'一组',departmentId:'d'}],positions:[{id:'p',name:'工程师'}],placements:[],expectedEmployees:[],employees:[],organization:{name:'测试公司',founderEmployeeId:null}});
        return respond({items:[],total:0});
      };
      return true;
    })()`);
    await ev('window.__cleanupState()');
    await ev('openOnboarding()');
    assert(await waitFor(browser,"$('onboardingDialog').open"));
    await ev('window.__cleanupFill()');
    await ev("$('onboardingCancel').click();true");
    assert(await ev('window.__cleanupCleared()'),'cancel must clear onboarding data');
    await ev('window.__cleanupState()');
    await ev('openOnboarding()');
    assert(await waitFor(browser,"$('onboardingDialog').open"));
    await ev('window.__cleanupFill()');
    await ev("$('onboardingDialog').dispatchEvent(new Event('cancel',{cancelable:true}));true");
    assert(await ev('window.__cleanupCleared()'),'dialog cancel must clear onboarding data');
    await ev('window.__cleanupState()');
    await ev('openOnboarding()');
    assert(await waitFor(browser,"$('onboardingDialog').open"));
    await ev('window.__cleanupMock.pending=true;window.__cleanupSetFile();previewOnboardingContract();true');
    assert(await waitFor(browser,"typeof window.__cleanupMock.resolve==='function'"));
    await ev("$('onboardingCancel').click();true");
    await ev("window.__cleanupMock.pending=false;window.__cleanupMock.resolve({fields:{employeeName:'延迟姓名',regularSalary:'延迟薪资'},mediaType:'application/pdf',sha256:'late'});true");
    await sleep(120);
    assert(await ev('window.__cleanupCleared()'),'stale preview must not repopulate onboarding data');
    await ev('window.__cleanupState()');
    await ev('openOnboarding()');
    assert(await waitFor(browser,"$('onboardingDialog').open"));
    await ev('window.__cleanupFill()');
    await ev("$('logout').click();true");
    assert(await waitFor(browser,"!state.token&&!$('login').hidden"));
    assert(await ev('window.__cleanupCleared()'),'logout must clear onboarding data');
    await ev('window.__cleanupState()');
    await ev('openOnboarding()');
    assert(await waitFor(browser,"$('onboardingDialog').open"));
    await ev("window.__cleanupMock.forbidden=true;window.__cleanupFill();previewOnboardingContract();true");
    assert(await waitFor(browser,"!state.token&&!$('login').hidden"));
    assert(await ev('window.__cleanupCleared()'),'HR 403 must clear onboarding data');
    await ev('window.__cleanupState();window.__cleanupMock.forbidden=false;window.__cleanupMock.success=true;true');
    await ev('openOnboarding()');
    assert(await waitFor(browser,"$('onboardingDialog').open"));
    await ev('window.__cleanupFill();true');
    await ev("$('onboardingSave').click();true");
    assert(await waitFor(browser,"!$('onboardingDialog').open&&!$('onboardingSave').disabled"));
    assert(await ev('window.__cleanupCleared()'),'successful onboarding must clear onboarding data');
    assert.equal(browser.errors.length,0,JSON.stringify(browser.errors));
    console.log('PASS browser: search ordering, reminder scope and cancellation, effective expiry, plan review, save recovery, and onboarding cleanup');
  }finally{browser.kill();}
}
main().catch(error=>{console.error(error);process.exitCode=1;});
