(() => {
  const f = window.__front = {longTasks: [], events: [], cls: 0, lcp: null, readyMs: null};
  for (const [type, receive, extra] of [
    ['longtask', e => f.longTasks.push({start:e.startTime, duration:e.duration}), {}],
    ['largest-contentful-paint', e => {f.lcp=e.startTime;}, {}],
    ['layout-shift', e => {if(!e.hadRecentInput)f.cls+=e.value;}, {}],
    ['event', e => {if(e.interactionId)f.events.push({name:e.name,duration:e.duration,id:e.interactionId});}, {durationThreshold:16}]
  ]) {
    try {new PerformanceObserver(list => list.getEntries().forEach(receive)).observe({type,buffered:true,...extra});} catch {}
  }
  const timer=setInterval(() => {
    try {
      const admin=location.pathname.endsWith('/admin.html');
      const ready=admin ? typeof state!=='undefined' && !!state.structure && Array.isArray(state.allEmployees)
        && state.employees?.length>0 && !document.getElementById('console').hidden
        : !!window.Pandora?.ready && Pandora.idle() && !!document.getElementById('dailyScroller');
      if(ready){f.readyMs=performance.now();clearInterval(timer);}
    } catch {}
  },10);
  f.snapshot=() => ({ready_ms:f.readyMs, fcp_ms:performance.getEntriesByName('first-contentful-paint')[0]?.startTime??null,
    lcp_ms:f.lcp, cls:f.cls, long_task_count:f.longTasks.length,
    long_task_total_ms:f.longTasks.reduce((s,e)=>s+e.duration,0),
    long_task_max_ms:Math.max(0,...f.longTasks.map(e=>e.duration)),
    observed_interaction_max_ms:Math.max(0,...f.events.map(e=>e.duration)),
    event_timing_count:f.events.length,dom_nodes:document.querySelectorAll('*').length,
    resources:performance.getEntriesByType('resource').length,
    transferred_bytes:performance.getEntriesByType('resource').reduce((s,e)=>s+e.transferSize,0),
    api_request_count:performance.getEntriesByType('resource').filter(e=>e.name.includes('/api/v1/')).length,
    api_total_ms:performance.getEntriesByType('resource').filter(e=>e.name.includes('/api/v1/')).reduce((s,e)=>s+e.duration,0),
    api_max_ms:Math.max(0,...performance.getEntriesByType('resource').filter(e=>e.name.includes('/api/v1/')).map(e=>e.duration)),
    navigation:performance.getEntriesByType('navigation').map(e=>({ttfb_ms:e.responseStart-e.requestStart,
      dom_content_loaded_ms:e.domContentLoadedEventEnd,load_ms:e.loadEventEnd,type:e.type}))[0]});
})();
