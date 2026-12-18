#!/usr/bin/env python3
"""Export real-browser observations as CSV, figures, Markdown and a PDF."""
import argparse
from collections import defaultdict
import csv
from html import escape
import json
import os
from pathlib import Path
import statistics

os.environ.setdefault('MPLCONFIGDIR','/private/tmp/week13-mpl')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.cidfonts import UnicodeCIDFont
from reportlab.platypus import SimpleDocTemplate,Paragraph,Table,TableStyle,Spacer,Image,PageBreak
from run_frontend import percentile


def main():
    parser=argparse.ArgumentParser();parser.add_argument('run',type=Path);args=parser.parse_args()
    root=args.run;out=root.parent;s=json.loads((root/'summary.json').read_text())
    assert s.get('fixture_cleaned') and not s['pilot']
    windows={}
    for n in [32,128]:
        with (root/f'api_pressure_{n}/results.jtl').open() as h:rows=list(csv.DictReader(h))
        windows[f'api_pressure_{n}']=(min(int(r['timeStamp']) for r in rows),max(int(r['timeStamp'])+int(r['elapsed']) for r in rows))
    classified=[]
    for original in s['samples']:
        row=original.copy()
        if row['scenario'] in windows:
            start,end=windows[row['scenario']]
            row['fully_inside_api_load']=start<=row['started_epoch_ms'] and row['finished_epoch_ms']<=end
            if not row['fully_inside_api_load']:
                row['original_scenario']=row['scenario'];row['scenario']+='_outside_load'
        classified.append(row)
    grouped=defaultdict(list)
    for row in classified:grouped[(row['scenario'],row['action'])].append(row)
    aggregates=[]
    for (scenario,action),samples in grouped.items():
        good=[r for r in samples if r['success']];values=[r['elapsed_ms'] for r in good]
        aggregates.append({'scenario':scenario,'action':action,'samples':len(samples),'failures':len(samples)-len(good),
                           'mean_ms':round(statistics.mean(values),2) if values else None,
                           'p50_ms':percentile(values,.5),'p95_ms':percentile(values,.95),'max_ms':max(values) if values else None,
                           'long_tasks':sum(r['long_tasks'] for r in good),'long_task_ms':round(sum(r['long_task_ms'] for r in good),2)})
    with (out/'交互明细.csv').open('w') as h:
        fields=sorted({key for row in classified for key in row});writer=csv.DictWriter(h,fields);writer.writeheader();writer.writerows(classified)
    with (out/'场景汇总.csv').open('w') as h:
        writer=csv.DictWriter(h,aggregates[0].keys());writer.writeheader();writer.writerows(aggregates)
    cold=[]
    for role in ['employee','admin']:
        pages=[r for r in s['page_metrics'] if r['scenario']=='cold' and r['role']==role]
        cold.append({'role':role,'n':len(pages),'ready_median_ms':round(statistics.median(r['ready_ms'] for r in pages),1),
                     'ready_max_ms':round(max(r['ready_ms'] for r in pages),1),
                     'fcp_median_ms':round(statistics.median(r['fcp_ms'] for r in pages if r['fcp_ms'] is not None),1),
                     'lcp_median_ms':round(statistics.median(r['lcp_ms'] for r in pages if r['lcp_ms'] is not None),1),
                     'cls_max':round(max(r['cls'] for r in pages),4),
                     'long_task_max_ms':round(max(r['long_task_max_ms'] for r in pages),1)})
    pressure={}
    for users in [32,128]:
        stage=root/f'api_pressure_{users}'
        with (stage/'results.jtl').open() as h:rows=list(csv.DictReader(h))
        first=min(int(r['timeStamp']) for r in rows);last=max(int(r['timeStamp'])+int(r['elapsed']) for r in rows)
        actions=[r for r in s['samples'] if r['scenario']==f'api_pressure_{users}']
        inside=sum(first<=r['started_epoch_ms'] and r['finished_epoch_ms']<=last for r in actions)
        pressure[str(users)]={**json.loads((stage/'summary.json').read_text()),'ui_actions':len(actions),'ui_actions_fully_inside_load':inside}
    by_key={(r['scenario'],r['action']):r for r in aggregates}
    pick=lambda scenario:by_key[(scenario,'open_daily_list')]
    a=pick('repeated_navigation');cpu=pick('cpu_4x');high=pick('api_pressure_128');multi=pick('browser_contexts_8')
    memory={row['name']:row for row in s['memory']}
    old=memory['employee_before_cycles'];new=memory['employee_after_cycles']
    conclusions=[f'全部场景共 {len(s["samples"])} 次交互采样，失败 {sum(not r["success"] for r in s["samples"])} 次；浏览器 JavaScript/console 错误 {len(s["browser_errors"])} 条。',
        f'500 条当日事项全部通过真实分页可达。单上下文连续操作中，打开事项列表 P95 {a["p95_ms"]:.0f} ms；4 倍 CPU 降速时 {cpu["p95_ms"]:.0f} ms。',
        f'后端 128 个 API 虚拟用户持续加压时，打开事项列表 P95 {high["p95_ms"]:.0f} ms；8 个浏览器上下文同时操作时为 {multi["p95_ms"]:.0f} ms。',
        f'50 轮页面切换前后显式 GC：员工页 JS 堆 {old["JSHeapUsedSize"]/1048576:.2f} -> {new["JSHeapUsedSize"]/1048576:.2f} MB；附着 DOM 节点 {old["attached_dom_nodes"]} -> {new["attached_dom_nodes"]}。短时变化不能证明泄漏或无泄漏。']
    worst=max((r for r in s['samples'] if r['success']),key=lambda r:r['elapsed_ms'])
    event_max=max(r['observed_interaction_max_ms'] for r in s['page_metrics'])
    conclusions.append(f'最慢就绪样本来自 {worst["scenario"]} / {worst["action"]}，耗时 {worst["elapsed_ms"]:.0f} ms，同一等待区间记录到 {worst["long_tasks"]} 个长任务；全轮 Event Timing 最慢事件 {event_max:.0f} ms。全局加载状态的等待不能等同连续主线程阻塞。')
    limits=[
        '本轮测试浏览器员工 Web 与 PC 管理端；未覆盖 Flutter/Android 原生界面，也没有用真实手机、真实公网或多台客户端。',
        '浏览器为本机无头 Edge；员工视口 390×844，管理端 1440×900。移动视口和 4 倍 CPU 降速不能等同某款手机。',
        '冷缓存指每次新建独立浏览器上下文，HTTP 缓存为空；同一浏览器、服务与操作系统缓存可能已预热，每端仅 5 次导航，不提供置信区间。',
        '业务就绪为页面数据和加载状态满足条件的时刻；FCP/LCP 来自 PerformanceObserver，受字体、图片与页面内容影响，不等同业务数据就绪。CLS 为本轮生命周期内非近期输入引起的位移之和，仅作实验室诊断。',
        '交互时间从浏览器端标记、Playwright 真实点击/输入，到目标状态并等待两次 requestAnimationFrame，包含自动化调度、滚动、网络与渲染；不是纯 JavaScript 执行时间，也不是正式 INP。搜索包含产品既有 250 ms 防抖。',
        'Event Timing 只报告观察到的最慢事件；长期现场 INP 需要真实用户采样。本轮没有将实验室交互耗时冒称 Core Web Vitals INP。',
        '端到端就绪条件包含 Pandora.idle()，它也等待全局后台请求；页签或弹层可能已经可见。因此长尾表示测试条件尚未完全就绪，不能直接解释为界面在整个期间无法操作。API 压力组每种交互实际只有 4 或 8 个窗内样本，P95 等于样本最大值，不能外推稳定尾部分布。',
        '长任务阈值为浏览器 longtask API 的 50 ms。记录到长任务表示主线程曾阻塞，需要进一步 CPU profile 才能定位到具体函数。',
        '4/8 上下文共享同机同一浏览器进程，使用同一大数据账号，只读操作；这是共同争用本机资源的诊断，不是生产并发用户容量。后台定时器/被遮挡页面节流已禁用。',
        '单上下文先分页加载全部 500 条事项，再进行切换；多上下文从默认首屏清单开始。各组的数据规模相同，但缓存与已渲染条数不同，跨场景数值不能视作优化效果。',
        '后台加压组主要观察已缓存列表和页面切换在资源争用时的响应，不代表新建、重新取数或保存等网络往返耗时；这类交互需另行测量。',
        '32/128 是后台 JMeter API 虚拟用户，沿用 80% 读/20% 创建混合比例；每档 45 秒、爬升 5 秒，应用/JMeter 最大堆各 768 MB、Hikari 8。业务数据在前端压力轮次间持续保留，本轮不用于替代此前每档恢复基线的后端前后对比。',
        '128 并发时部分交互完成于 45 秒负载窗口之外。报告按原始 JTL 时间戳核验，主图和压力组仅统计完全位于负载窗口内的操作；其余样本以 outside_load 单列，原始数据全部保留。',
        '负载发生器、浏览器、应用与数据库共享本机资源；没有单独规定产品 SLA，也没有数小时耐久性或生产容量结论。']
    figs=out/'figures';figs.mkdir(exist_ok=True)
    names=['repeated_navigation','cpu_4x','api_pressure_32','api_pressure_128','browser_contexts_4','browser_contexts_8']
    labels=['Single context','CPU 4x','API load 32','API load 128','4 contexts','8 contexts']
    figure,axes=plt.subplots(1,2,figsize=(10,4),layout='constrained')
    for action,label in [('open_daily_list','Daily list'),('company_tab','Company tab'),('home_tab','Home tab')]:
        axes[0].plot(labels,[by_key[(name,action)]['p95_ms'] for name in names],'-o',label=label)
    axes[0].set_ylabel('P95 end-to-end milliseconds');axes[0].tick_params(axis='x',rotation=30);axes[0].legend(fontsize=8);axes[0].grid(alpha=.2)
    axes[0].set_title('Real browser interaction observations',loc='left')
    for label,names_pair in [('Employee',['employee_before_cycles','employee_after_cycles']),('Admin',['admin_before_cycles','admin_after_cycles'])]:
        axes[1].plot(['Before cycles','After cycles'],[memory[name]['JSHeapUsedSize']/1048576 for name in names_pair],'-o',label=label)
    axes[1].set_title('JS heap after explicit GC',loc='left');axes[1].set_ylabel('MB');axes[1].legend();axes[1].grid(alpha=.2)
    figure.savefig(figs/'frontend-pressure.png',dpi=200);figure.savefig(figs/'frontend-pressure.svg');plt.close(figure)
    analysis={'conclusions':conclusions,'cold':cold,'aggregates':aggregates,'backend_pressure':pressure,'limits':limits}
    (out/'analysis.json').write_text(json.dumps(analysis,ensure_ascii=False,indent=2)+'\n')
    table='| 场景 | 交互 | 样本 | P50 ms | P95 ms | 最大 ms | 长任务数 |\n|---|---|---:|---:|---:|---:|---:|\n'
    table+='\n'.join(f'| {r["scenario"]} | {r["action"]} | {r["samples"]} | {r["p50_ms"]:.0f} | {r["p95_ms"]:.0f} | {r["max_ms"]:.0f} | {r["long_tasks"]} |' for r in aggregates)
    md='# 前端浏览器压力测试\n\n'+'\n\n'.join(conclusions)+'\n\n## 环境\n\n'
    md+=f'{s["started"]}；{s["platform"]}；Edge {s["browser"]}；Playwright {s["playwright"]}；{s["data"]}。\n\n'
    cold_table='| 页面 | 次数 | 就绪中位 ms | 就绪最大 ms | FCP 中位 ms | LCP 中位 ms | CLS 最大 |\n|---|---:|---:|---:|---:|---:|---:|\n'
    cold_table+='\n'.join(f'| {r["role"]} | {r["n"]} | {r["ready_median_ms"]} | {r["ready_max_ms"]} | {r["fcp_median_ms"]} | {r["lcp_median_ms"]} | {r["cls_max"]} |' for r in cold)
    md+=table+'\n\n![交互与内存](figures/frontend-pressure.png)\n\n## 冷缓存导航\n\n'+cold_table
    md+='\n\n## API 加压时间窗核验\n\n'+'\n\n'.join(f'{n} API 虚拟用户：{p["requests"]} 次请求，失败 {p["errors"]}；{p["ui_actions_fully_inside_load"]}/{p["ui_actions"]} 次交互完全落在实际 JTL 测量时间窗内。' for n,p in pressure.items())
    md+='\n\n## 范围与口径\n\n'+'\n\n'.join(limits)
    md+='\n\n原始证据为 formal-run/summary.json、交互明细.csv、两个 API 加压目录的原始 JTL 以及页面截图。普通 8080 服务未切换，临时库及鉴权文件已清理。未修改产品前端代码。\n'
    (out/'前端压力测试报告.md').write_text(md)
    pdfmetrics.registerFont(UnicodeCIDFont('STSong-Light'))
    body=ParagraphStyle('body',fontName='STSong-Light',fontSize=10,leading=16,spaceAfter=8,wordWrap='CJK')
    title=ParagraphStyle('title',parent=body,fontSize=21,leading=29,spaceAfter=16,textColor=colors.HexColor('#146C80'))
    head=ParagraphStyle('head',parent=body,fontSize=14,leading=21,spaceBefore=8,spaceAfter=10,textColor=colors.HexColor('#146C80'))
    cell=ParagraphStyle('cell',parent=body,fontSize=8,leading=12,spaceAfter=0)
    story=[]
    def para(text,style=body):story.append(Paragraph(escape(str(text)),style))
    def tab(rows,widths):
        table=Table([[Paragraph(escape(str(v)),cell) for v in row] for row in rows],colWidths=widths,repeatRows=1)
        table.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#E6F0F2')),('VALIGN',(0,0),(-1,-1),'TOP'),
            ('LINEBELOW',(0,0),(-1,-1),.3,colors.HexColor('#D6E1E5')),('TOPPADDING',(0,0),(-1,-1),5),('BOTTOMPADDING',(0,0),(-1,-1),5)]))
        story.append(table);story.append(Spacer(1,8))
    para('前端浏览器压力测试',title)
    for text in conclusions:para(text)
    para('环境与数据',head);para(f'{s["started"]} / Edge {s["browser"]} / Playwright {s["playwright"]}')
    para(f'{s["cpu_logical"]} 个逻辑 CPU，{s["ram_gb"]} GB 内存；256 名员工、1,200 条基线任务，测试账号当日 500 条事项，其中 100 条跨 7 天。')
    para('同一开发机、无头浏览器和合成数据；本报告不设未经确认的产品 SLA。测试只修改隔离夹具中的数据，产品前端代码与普通 8080 服务未变。')
    story.append(PageBreak());para('冷缓存导航与交互',title)
    tab([['页面 / 次数','就绪中位 ms','就绪最大 ms','FCP 中位 ms','LCP 中位 ms','CLS 最大'],
         *[[r['role']+' / '+str(r['n']),r['ready_median_ms'],r['ready_max_ms'],r['fcp_median_ms'],r['lcp_median_ms'],r['cls_max']] for r in cold]],[90,80,80,80,80,70])
    tab([['场景 / 交互','n','P50 ms','P95 ms','最大 ms','长任务'],
         *[[r['scenario']+' / '+r['action'],r['samples'],f'{r["p50_ms"]:.0f}',f'{r["p95_ms"]:.0f}',f'{r["max_ms"]:.0f}',r['long_tasks']] for r in aggregates if r['scenario']!='warmup']],[200,36,61,61,61,61])
    story.append(PageBreak());para('资源压力与后台负载',title)
    story.append(Image(str(figs/'frontend-pressure.png'),width=480,height=192))
    para('后台负载时间窗',head)
    for n,row in pressure.items():para(f'{n} API 虚拟用户：{row["requests"]} 次请求，失败 {row["errors"]}；{row["ui_actions_fully_inside_load"]}/{row["ui_actions"]} 次 UI 交互完全落在原始 JTL 时间窗。')
    para('内存采样',head)
    tab([['时点','GC 后 JS 堆 MB','DOM 节点','事件监听'],*[[r['name'],f'{r["JSHeapUsedSize"]/1048576:.2f}',r['attached_dom_nodes'],r['JSEventListeners']] for r in s['memory']]],[220,100,80,80])
    story.append(PageBreak());para('解释与适用范围',title)
    for text in limits:para(text)
    para('证据与复现',head);para('正式每次交互、页面性能、GC 后内存与错误见 formal-run/summary.json 和交互明细.csv；后台加压保留 JTL。运行方式见 backend/tests/performance/FRONTEND.md。私有令牌文件已移除，临时库及服务已清理。')
    def footer(c,doc):c.setFont('STSong-Light',8);c.drawString(16*mm,12*mm,'潘多拉 / 前端压力测试 / 2026-12-17');c.drawRightString(194*mm,12*mm,str(doc.page))
    SimpleDocTemplate(str(out/'前端压力测试报告.pdf'),pagesize=(210*mm,297*mm),leftMargin=16*mm,rightMargin=16*mm,topMargin=16*mm,bottomMargin=20*mm,title='潘多拉前端浏览器压力测试',author='项目性能测试').build(story,onFirstPage=footer,onLaterPages=footer)
    print(json.dumps(conclusions,ensure_ascii=False))


if __name__=='__main__':main()
