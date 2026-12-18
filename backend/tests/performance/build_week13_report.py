#!/usr/bin/env python3
"""Build the course-aligned report and plots strictly from saved JMeter evidence."""
import argparse
import csv
import datetime as dt
from html import escape
import json
import math
import os
from pathlib import Path
import re
import statistics
import zipfile

os.environ.setdefault('MPLCONFIGDIR','/private/tmp/week13-mpl')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.cidfonts import UnicodeCIDFont
from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, Image, PageBreak


def read_csv(path):
    with path.open() as handle:return list(csv.DictReader(handle))


def p95(values):
    values=sorted(values)
    return values[max(0,math.ceil(len(values)*.95)-1)] if values else 0


def resources(stage, root, cpus):
    samples=read_csv(root/stage['name']/'results.jtl')
    start=min(int(r['timeStamp']) for r in samples)
    end=max(int(r['timeStamp'])+int(r['elapsed']) for r in samples)
    rows=[r for r in read_csv(root/stage['name']/'resources.csv') if start<=int(r['timestamp'])<=end]
    jmx=[r for r in read_csv(root/stage['name']/'jmx.csv') if start<=int(r['timestamp'])<=end]
    assert rows and jmx,stage['name']
    def mean(key):return round(statistics.mean(float(r[key]) for r in rows),2)
    def maximum(key):return round(max(float(r[key]) for r in rows),2)
    return {'app_cpu_core_avg':mean('app_cpu_core_percent'),'app_cpu_machine_avg':round(mean('app_cpu_core_percent')/cpus,2),
        'app_rss_peak_mb':maximum('app_rss_mb'),'mysql_cpu_core_avg':mean('mysql_cpu_core_percent'),
        'jmeter_cpu_core_avg':mean('jmeter_cpu_core_percent'),'system_cpu_avg':mean('system_cpu_percent'),
        'system_cpu_max':maximum('system_cpu_percent'),'host_disk_read_mbps':round(mean('host_disk_read_bps')/1048576,3),
        'host_disk_write_mbps':round(mean('host_disk_write_bps')/1048576,3),
        'host_net_rx_mbps':round(mean('host_net_rx_bps')/1048576,3),'host_net_tx_mbps':round(mean('host_net_tx_bps')/1048576,3),
        'heap_peak_mb':round(max(float(r['heap_used_mb']) for r in jmx),2),
        'java_threads_max':max(int(r['java_threads']) for r in jmx),
        'db_pending_max':max(int(r['db_pending']) for r in jmx),'db_active_max':max(int(r['db_active']) for r in jmx),
        'gc_count':int(jmx[-1]['gc_count'])-int(jmx[0]['gc_count']),
        'gc_ms':int(jmx[-1]['gc_ms'])-int(jmx[0]['gc_ms'])}


def main():
    parser=argparse.ArgumentParser();parser.add_argument('run',type=Path);args=parser.parse_args()
    root=args.run.resolve();report=json.loads((root/'summary.json').read_text())
    assert report.get('fixture_cleaned') and len(report['stages'])==12,'A complete run is required'
    output=root.parent;figures=output/'figures';figures.mkdir(exist_ok=True)
    # JMeter 5.6.3 formats the literal "ms" as minute/second in dashboard headers.
    # Correct only those display cells from raw epochs; never rewrite JTL or statistics.
    display_corrections=[]
    for stage in report['stages']:
        rows=read_csv(root/stage['name']/'results.jtl')
        begin=min(int(r['timeStamp']) for r in rows)
        end=max(int(r['timeStamp'])+int(r['elapsed']) for r in rows)
        texts={label:dt.datetime.fromtimestamp(value/1000,dt.timezone(dt.timedelta(hours=8))).strftime('%Y-%m-%d %H:%M:%S.%f')[:-3]+' UTC+8'
               for label,value in [('Start Time',begin),('End Time',end)]}
        for page in (root/stage['name']/'dashboard').rglob('*.html'):
            html=page.read_text()
            for label,value in texts.items():
                html=re.sub(r'(<td>'+label+r'</td>\s*<td>).*?(</td>)',lambda m:m[1]+value+m[2],html,flags=re.S)
            page.write_text(html)
        display_corrections.append({'stage':stage['name'],'from_raw_jtl':True,**texts})
    (root/'dashboard-date-display.json').write_text(json.dumps(display_corrections,ensure_ascii=False,indent=2)+'\n')
    stages=[s for s in report['stages'] if s['name']!='pilot']
    for stage in stages:
        stage['resources']=resources(stage,root,report['cpu_logical'])
        stage['observed_max_threads']=max(int(r['grpThreads']) for r in read_csv(root/stage['name']/'results.jtl'))
        stage['all_endpoints_working_criterion_pass']=all(v['p95_ms']<=1000 and v['error_percent']<=1 for v in stage['endpoints'].values())
    (root/'analysis.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    fields=['name','users','requests','rps','successful_rps','mean_ms','p50_ms','p95_ms','p99_ms','error_percent','working_criterion_pass']
    with (output/'aggregate.csv').open('w') as handle:
        out=csv.DictWriter(handle,fields,extrasaction='ignore');out.writeheader();out.writerows(stages)
    load=[s for s in stages if s['name'].startswith(('idle','load','stress'))]
    plt.rcParams.update({'font.family':'DejaVu Sans','font.size':10,'axes.spines.top':False,'axes.spines.right':False,'figure.dpi':150})
    fig,axes=plt.subplots(2,2,figsize=(9,6),layout='constrained')
    x=[s['users'] for s in load]
    for ax,metric,title,ylabel in [(axes[0,0],'rps','Throughput','Requests / second'),(axes[0,1],'p95_ms','Response time','P95 (ms)'),
                                  (axes[1,0],'error_percent','Request failures','Error (%)'),(axes[1,1],'db_pending_max','DB connection queue','Max waiting threads')]:
        ax.plot(x,[s[metric] for s in load],'-o',color='#176B78',linewidth=2)
        ax.set_xscale('log',base=2);ax.set_xticks(x,[str(i) for i in x]);ax.set_xlabel('Concurrent virtual users');ax.set_ylabel(ylabel);ax.set_title(title,loc='left',fontweight='bold');ax.grid(alpha=.2)
        if metric=='p95_ms':ax.axhline(1000,color='#C76A43',linestyle='--',label='Local working criterion');ax.legend(fontsize=8)
    fig.savefig(figures/'load-curve.png',dpi=200);fig.savefig(figures/'load-curve.svg');plt.close(fig)
    soak=next(s for s in stages if s['name']=='soak_8')
    samples=read_csv(root/'soak_8/results.jtl');start=min(int(r['timeStamp']) for r in samples)
    finish=max(int(r['timeStamp'])+int(r['elapsed']) for r in samples)
    bins={}
    for row in samples:bins.setdefault((int(row['timeStamp'])-start)//10000,[]).append(int(row['elapsed']))
    jmx=read_csv(root/'soak_8/jmx.csv');jmx=[r for r in jmx if start<=int(r['timestamp'])<=finish]
    fig,axes=plt.subplots(3,1,figsize=(9,6),layout='constrained',sharex=True)
    axes[0].plot([b*10 for b in sorted(bins)],[len(bins[b])/max(.001,min(10,(finish-start)/1000-b*10)) for b in sorted(bins)],'-o',markersize=3,color='#176B78');axes[0].set_ylabel('Requests / s')
    axes[1].plot([b*10 for b in sorted(bins)],[p95(bins[b]) for b in sorted(bins)],'-o',markersize=3,color='#C76A43');axes[1].set_ylabel('P95 (ms)')
    axes[2].plot([(int(r['timestamp'])-start)/1000 for r in jmx],[float(r['heap_used_mb']) for r in jmx],color='#176B78');axes[2].set_ylabel('Heap used (MB)');axes[2].set_xlabel('Elapsed seconds')
    for ax in axes:ax.grid(alpha=.2)
    axes[0].set_title('180-second stability sample: 8 users, 200 ms request interval',loc='left',fontweight='bold')
    fig.savefig(figures/'stability.png',dpi=200);fig.savefig(figures/'stability.svg');plt.close(fig)
    passing=[s for s in load if s['working_criterion_pass']];failed=[s for s in load if not s['working_criterion_pass']]
    max_pass=max((s['users'] for s in passing),default=0)
    first_fail=min((s['users'] for s in failed),default=None)
    total=sum(s['requests'] for s in stages);errors=sum(s['errors'] for s in stages)
    best=max(load,key=lambda s:s['successful_rps'])
    recovery=next(s for s in stages if s['name']=='recovery_1');idle=load[0]
    login=[s for s in stages if s['mode']=='login']
    load8=next(s for s in stages if s['name']=='load_8')
    worst8=max(load8['endpoints'].items(),key=lambda pair:pair[1]['p95_ms'])
    findings=[
        f'按本轮整体工作判据，混合负载中最大通过的已测档位为 {max_pass} 并发；首次未通过的已测档位为 {first_fail if first_fail else "未出现"}。档位之间未测，不能据此给出精确极限。',
        f'混合负载最高成功吞吐出现在 {best["users"]} 并发，为 {best["successful_rps"]:.2f} 次/秒，P95 {best["p95_ms"]:.0f} 毫秒。',
        f'稳定性测试 180 秒、8 并发、每次请求前固定等待 200 毫秒：错误率 {soak["error_percent"]:.3f}%，P95 {soak["p95_ms"]:.0f} 毫秒。该时长只支持短时稳定性观察。',
        f'恢复档位 1 并发：P95 {recovery["p95_ms"]:.0f} 毫秒、错误率 {recovery["error_percent"]:.3f}%；初始同档位 P95 {idle["p95_ms"]:.0f} 毫秒。各档之间重启并恢复基线，因此这是恢复后的独立低负载复测，不能证明同进程自然恢复。',
        '公司级写锁和共用的 8 个数据库连接构成主要约束。JMX 的连接活跃数与等待队列提供直接观测；任务查询的组织树构建和候选任务加载也增加 CPU、SQL 和对象分配成本。',
        '登录接口采用 BCrypt 强度 12，且密码校验在事务内。登录测试与普通业务分开统计，避免将其 CPU 成本混入业务接口响应时间。']
    endpoint_finding=f'整体 P95 会掩盖低占比接口的长尾。8 并发时，{worst8[0]} 的接口 P95 为 {worst8[1]["p95_ms"]:.0f} 毫秒；因此整体档位满足判据不等于所有核心接口均满足。应对每个端点分别设定和检查指标。'
    error_details='；'.join(f'{s["name"]} / {label}：{v["errors"]} 次' for s in stages for label,v in s['endpoints'].items() if v['errors']) or '无失败请求'
    table_header='| 场景 | 并发 | 请求数 | 均值 ms | P95 ms | P99 ms | 成功请求/秒 | 错误率 | 整体判据 |\n|---|---:|---:|---:|---:|---:|---:|---:|---|'
    table_rows='\n'.join(f'| {s["name"]} | {s["users"]} | {s["requests"]} | {s["mean_ms"]:.1f} | {s["p95_ms"]:.0f} | {s["p99_ms"]:.0f} | {s["successful_rps"]:.2f} | {s["error_percent"]:.3f}% | {"满足" if s["working_criterion_pass"] else "未满足"} |' for s in stages)
    resource_header='| 场景 | 应用 CPU 单核% 均值 | 应用 RSS 峰值 MB | 堆峰值 MB | DB 等待峰值 | 主机 CPU 均值% |\n|---|---:|---:|---:|---:|---:|'
    resource_rows='\n'.join(f'| {s["name"]} | {s["resources"]["app_cpu_core_avg"]:.1f} | {s["resources"]["app_rss_peak_mb"]:.1f} | {s["resources"]["heap_peak_mb"]:.1f} | {s["resources"]["db_pending_max"]} | {s["resources"]["system_cpu_avg"]:.1f} |' for s in stages)
    markdown=f'''# 潘多拉非功能性测试报告：性能测试部分

测试日期：{report['started']}。本报告基于《Week13 性能测试》课件第 28 页提交要求，使用 Apache JMeter 对核心接口进行本机负载测试。

## 结论

正式场景（不含预检）共 {total:,} 次请求，失败 {errors:,} 次。失败分布：{error_details}。响应时间、吞吐量和错误率均由原始 JTL 计算；HTTP 200/201 之外的状态或 JSON 业务结构断言失败均计入错误。客户端写入超时不表示数据库必定回滚，测试没有自动重试这些请求。

'''+''.join('- '+s+'\n' for s in findings)+ '- '+endpoint_finding+'\n'+f'''
## 课件要求覆盖

| 课件内容 | 本次落实 | 证据 |
|---|---|---|
| 第 28 页：JMeter 或 Locust 测试核心接口 | Apache JMeter 5.6.3，命令行模式 | week13.jmx、各阶段 command.json |
| 并发用户数、响应时间、吞吐量、错误率 | 1、8、32、64、128、256 用户混合负载；独立登录负载 | aggregate.csv、results.jtl、dashboard |
| 第 8–10 页：压力、负载、并发测试 | 阶梯负载、峰值压力、180 秒稳定性、幂等/版本竞争 | 各阶段 JTL、summary.json |
| 第 7、17 页：资源利用率 | CPU、RSS、堆/GC、主机磁盘及网络 I/O、连接活跃和等待 | resources.csv、jmx.csv |
| 第 28 页：安全或可用性二选一 | 本次请求范围为性能测试，该另选项尚未开展 | 本报告仅覆盖课程提交中的性能部分 |

## 环境和设计

- {report['platform']}，{report['cpu_logical']} 个逻辑 CPU，内存 {report['ram_gb']} GB；Java 21，Spring Boot 3.5.16，MySQL {report['mysql_version']}。
- 应用与 JMeter 各配置 256 MB 初始、768 MB 最大堆。应用数据库连接池上限 8，业务 worker 开启；外部短信和节假日后台刷新关闭。
- 本机独立服务端口 18228，随机临时数据库；普通 8080 服务和业务库未被重启或写入测试数据。数据库服务进程仍与本机其他库共用。
- 256 个独立合成员工账号、1,200 条基线任务、每员工一条日志和每日事项，通知通过真实事件投递生成。业务会话在夹具中预先建立，普通业务场景不包含登录耗时；独立登录场景走真实认证接口。
- 账号 CSV 每轮从账号池取身份；JMeter 线程数为在途虚拟用户数，不能换算为同时在线人数。采用闭环连续请求，普通负载/压力场景不设置思考时间；稳定性场景每次请求前等待 200 毫秒。
- 每档开始前恢复同一份私有数据库快照、重启独立应用，再发出 30 次预热读取。各档完整统计包含最多 5 秒的线性爬升和请求收尾；测试过程中创建的数据继续保留到本档结束。
- 混合比例：任务列表 40%；任务详情、日志、通知、每日事项列表各 10%；每日事项创建、任务创建各 10%。每次写入使用独立幂等键。
- 时长：1 并发基线 35 秒；8/32/64/128/256 并发各 45 秒；稳定性 180 秒；低负载复测 30 秒；登录 1 并发 20 秒、8/16 并发各 30 秒。预检 8 秒单独保存，不计入正式汇总。
- 课件没有给出数值 SLA。本轮选择 P95 ≤ 1,000 毫秒且错误率 ≤ 1% 作为工作判据；吞吐量用于对比，不额外设置未获确认的吞吐目标。

## 结果

{table_header}
{table_rows}

![负载曲线](figures/load-curve.png)

P95/P99 使用最近秩法；响应时间包含完整 HTTP 请求至响应读取，吞吐分母为首请求开始至末请求完成。successful_rps 仅计断言成功的请求；HTTP 请求次数不等同于业务事务数。

### 8 并发核心接口明细

{endpoint_finding}

| 接口 | 请求数 | 平均 ms | P95 ms | P99 ms | 错误率 |
|---|---:|---:|---:|---:|---:|
'''+ '\n'.join(f'| {label} | {v["requests"]} | {v["mean_ms"]:.1f} | {v["p95_ms"]:.0f} | {v["p99_ms"]:.0f} | {v["error_percent"]:.3f}% |' for label,v in load8['endpoints'].items())+f'''

## 资源与稳定性

{resource_header}
{resource_rows}

应用 CPU 以单个逻辑核 100% 计，可超过 100%；除以 {report['cpu_logical']} 才是整机容量比例。JMeter 与 MySQL 进程 CPU/RSS、主机磁盘读写和网络收发详见 analysis.json 与原始 CSV；主机级 I/O 不可完全归因于被测应用。资源按 1 秒采样，短暂峰值可能未被捕获。

![稳定性时间序列](figures/stability.png)

稳定性前后执行一次测试进程的显式 GC，保留命令输出及末次堆信息。创建新任务会增加业务数据和存活对象，180 秒观察不能证明不存在内存泄漏。

## 并发正确性

正式运行开始前及结束后均执行真实并发请求：16 次相同幂等键创建返回同一事项 ID；8 次持有同一版本的更新恰好 1 次成功、7 次 412。该预期冲突单独记录在 summary.json，不混入负载错误率。

## 改进顺序

1. 先针对连接等待和公司锁等待测量每条路由、每个 worker 阶段的耗时，缩短持锁事务；批量化事件处理并避免在锁内执行高成本工作。
2. 优化组织树重复读取及任务候选加载，将可下推的筛选和分页交给数据库，保留版本和权限复核。
3. 为登录突发提供限流，考虑把密码计算移到短事务之外并在提交时重新验证账号状态。
4. 在相同数据和目标 SLA 下再比较连接池、调度资源和实例数。逐步细化公司级锁时，补足组织变更、交接、审批与幂等的竞争验证。

## 范围和证据

本次测试是本机 API 性能测试，包含负载发生器争用资源、单轮采样和较短稳定性窗口。未覆盖浏览器 LCP/FCP、移动端、真实公网、SSE 大连接数、PDF/Excel 批量操作或数小时耐久性。任务创建会触发审批申请，审核确认接口没有单独加压；没有据此给出生产用户容量承诺。各档重启恢复基线，恢复档不能用于判断同进程承压后的自动恢复能力。

JMeter 仪表盘目录位于 formal-run/各场景/dashboard/index.html；每个场景保留 results.jtl、resources.csv、jmx.csv、console.log 和 command.json。JMeter 5.6.3 在 `ms` 时间戳模式下的页面起止时间显示已根据原始 JTL 规范化为完整日期，记录在 dashboard-date-display.json；原始 JTL 和原生统计未修改。原始鉴权 CSV 和数据库快照已清除，临时应用和临时数据库已清理。

应用 JAR SHA-256：`{report['jar_sha256']}`。

官方工具资料：[JMeter 下载与校验](https://jmeter.apache.org/download_jmeter.cgi)、[命令行报告生成](https://jmeter.apache.org/usermanual/generating-dashboard.html)。课件中上传飞书的说明属于课程提交要求，本次没有执行上传。
'''
    (output/'性能测试报告.md').write_text(markdown)
    # Produce a readable Chinese PDF with explicit evidence and a compact visual layout.
    pdfmetrics.registerFont(UnicodeCIDFont('STSong-Light'))
    normal=ParagraphStyle('body',fontName='STSong-Light',fontSize=10,leading=16,spaceAfter=7,wordWrap='CJK',textColor=colors.HexColor('#25313B'))
    title=ParagraphStyle('title',parent=normal,fontSize=22,leading=30,spaceAfter=16,textColor=colors.HexColor('#176B78'))
    heading=ParagraphStyle('heading',parent=normal,fontSize=15,leading=22,spaceBefore=8,spaceAfter=10,textColor=colors.HexColor('#176B78'))
    small=ParagraphStyle('small',parent=normal,fontSize=8,leading=12)
    cell=ParagraphStyle('cell',parent=normal,fontSize=8,leading=12,spaceAfter=0)
    story=[]
    def para(text,style=normal):story.append(Paragraph(escape(str(text).replace('·','/')).replace('\n','<br/>'),style))
    def table(data,widths=None):
        data=[[Paragraph(escape(str(v)),cell) for v in row] for row in data]
        tab=Table(data,colWidths=widths,repeatRows=1,hAlign='LEFT')
        tab.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#E7F0F1')),('VALIGN',(0,0),(-1,-1),'TOP'),
            ('LINEBELOW',(0,0),(-1,0),.8,colors.HexColor('#176B78')),('LINEBELOW',(0,1),(-1,-1),.3,colors.HexColor('#DAE1E5')),
            ('LEFTPADDING',(0,0),(-1,-1),6),('RIGHTPADDING',(0,0),(-1,-1),6),('TOPPADDING',(0,0),(-1,-1),6),('BOTTOMPADDING',(0,0),(-1,-1),6)]));story.append(tab);story.append(Spacer(1,9))
    def page():story.append(PageBreak())
    para('潘多拉 / 性能测试报告',title);para('Week13 非功能性测试 · 性能部分',heading)
    para('测试开始：'+dt.datetime.fromisoformat(report['started']).strftime('%Y-%m-%d %H:%M:%S UTC+8'));para(f'工具：Apache JMeter 5.6.3　正式请求：{total:,}　失败：{errors:,}')
    for finding in findings[:4]:para(finding)
    para(endpoint_finding)
    para('课件要求覆盖',heading)
    table([['要求','落实'],['核心 API 负载与四项指标','JMeter 线程组、HTTP 取样器、业务断言；记录并发、完整响应时间、吞吐、错误率'],
        ['负载 / 压力 / 并发','1–256 并发阶梯、180 秒稳定性、并发幂等和版本竞争'],['资源占用','CPU、RSS、JVM 堆/GC、主机磁盘及网络 I/O、数据库连接与等待'],
        ['安全或可用性二选一','该项另选测试未执行，本报告只覆盖性能部分']],[100,380])
    page();para('环境、场景与判据',title)
    for text in [f"{report['platform']} / {report['cpu_logical']} 逻辑 CPU / {report['ram_gb']} GB RAM / Java 21 / Spring Boot 3.5.16 / MySQL {report['mysql_version']}",
        '应用与 JMeter 各使用 -Xms256m -Xmx768m；数据库池 8；业务 worker 开启；外部短信及节假日后台刷新关闭。',
        '独立应用监听 18228，使用随机临时库。现有 8080 服务和业务数据没有被修改。MySQL 进程仍与本机其他数据库共用。',
        '256 个独立合成账号，1,200 条初始任务，每人一条日志及事项，真实事件生成通知。普通业务场景使用预建有效会话；登录单独测试。',
        '每一档开始前恢复相同的私有快照、重启被测进程并发出 30 次预热请求。完整统计含最多 5 秒线性爬升及收尾；测试中新增数据保留至该档结束。',
        '虚拟用户线程每轮从账号池取身份。普通场景采用闭环连续请求、无思考时间；稳定性每次请求前固定等待 200 毫秒。',
        '时长：1 并发基线 35 秒；8/32/64/128/256 并发各 45 秒；稳定性 180 秒；低负载复测 30 秒；登录 1 并发 20 秒、8/16 并发各 30 秒。8 秒预检单独保存。',
        '课件未给定数值 SLA。本轮工作判据：P95 ≤ 1 秒，错误率 ≤ 1%。这是评估假设，不是既有产品或课程数值要求。']:para(text)
    table([['请求','比例'],['任务列表','40%'],['任务详情 / 日志 / 通知 / 每日事项列表','各 10%'],['每日事项创建 / 任务创建','各 10%']],[350,130])
    para('HTTP 200/201 与 JSON 必需字段共同断言；失败状态、超时及业务结构断言失败均计入错误。写入均使用独立幂等键，响应正文和鉴权信息不进入结果文件。')
    page();para('阶梯负载与峰值压力',title)
    table([['并发','请求数','成功/秒','P95 ms','P99 ms','错误率'],*[[s['users'],s['requests'],f"{s['successful_rps']:.2f}",f"{s['p95_ms']:.0f}",f"{s['p99_ms']:.0f}",f"{s['error_percent']:.3f}%"] for s in load]],[50,80,85,80,80,105])
    story.append(Image(str(figures/'load-curve.png'),width=480,height=320))
    para('图中横轴为 JMeter 虚拟用户数，工作判据为本次选择。已测档位之间没有插值测试；完整接口明细和错误码见原始报告。',small)
    page();para('核心接口明细（8 并发）',title)
    table([['接口','请求数','均值 ms','P95 ms','P99 ms','错误率'],*[[label,v['requests'],f"{v['mean_ms']:.1f}",f"{v['p95_ms']:.0f}",f"{v['p99_ms']:.0f}",f"{v['error_percent']:.3f}%"] for label,v in load8['endpoints'].items()]],[130,65,70,70,70,75])
    para(endpoint_finding)
    para('8 并发场景的业务写入延迟需要单独分析。即使请求没有失败，长尾响应也会影响用户体验。公司锁由前台写入与事件 worker 共用，可结合 JMX 和后续锁等待跟踪定位周期性延迟。')
    page();para('资源占用与短时稳定性',title)
    table([['场景','应用 CPU 核%','RSS MB','堆 MB','DB 等待'],*[[s['name'],f"{s['resources']['app_cpu_core_avg']:.1f}",f"{s['resources']['app_rss_peak_mb']:.1f}",f"{s['resources']['heap_peak_mb']:.1f}",s['resources']['db_pending_max']] for s in load+[soak]]],[100,105,95,90,90])
    para(f'CPU 采用单核 100% 口径，整机占比需再除以 {report["cpu_logical"]}。按 1 秒采样，主机磁盘/网络及 MySQL 指标包含其他本机活动。',small)
    story.append(Image(str(figures/'stability.png'),width=480,height=320))
    para('稳定性 180 秒，只支持短时观察；创建业务数据也会增加对象数量，不能据此证明不存在内存泄漏。',small)
    page();para('登录、竞争与恢复',title)
    table([['登录并发','请求数','成功/秒','P95 ms','错误率'],*[[s['users'],s['requests'],f"{s['successful_rps']:.2f}",f"{s['p95_ms']:.0f}",f"{s['error_percent']:.3f}%"] for s in login]],[80,100,100,100,100])
    para(findings[-1]);para(findings[3])
    para('并发正确性',heading)
    para('测试开始前及结束后各执行一次：16 个相同幂等键请求得到同一事项 ID；8 个持同一版本的修改得到 1 次成功、7 次 412。预期的版本冲突单独记录，不混入负载错误率。')
    para('失败分布：'+error_details+'。客户端写入超时不表示数据库必定回滚；本轮没有自动重试超时请求。')
    para('瓶颈与改进顺序',heading)
    for text in findings[4:5]+['1. 定位每条路由及 worker 的连接等待与公司锁等待，缩短持锁事务，批量化事件处理。',
        '2. 减少组织树重复构建及候选任务装载，把筛选和分页下推至数据库，并保留权限、版本复核。',
        '3. 对登录突发限流，将密码计算与短事务分离时重新验证账号状态。',
        '4. 在同样数据和目标判据下复测池大小与部署策略；细化公司锁之前补足组织、审批、交接竞争验证。']:para(text)
    page();para('证据、复现与适用范围',title)
    for text in ['原始证据：formal-run/<场景>/results.jtl、resources.csv、jmx.csv、console.log、command.json；JMeter HTML 仪表盘位于 dashboard/index.html。',
        '汇总：aggregate.csv、formal-run/summary.json、formal-run/analysis.json。图表同时保留 PNG 与 SVG；测试计划为 week13.jmx。',
        '测试使用私有临时账号文件和数据库快照，结束后已删除；临时应用和临时库已清理。没有上传课程飞书文件夹。',
        '本机客户端、应用与数据库争用资源；单轮采样和 3 分钟稳定性不能代替生产环境数小时耐久性。未测浏览器/移动端前端性能、真实公网、SSE 大连接及 PDF/Excel 批量处理。',
        '每档之间重启并恢复基线，恢复档是独立低负载复测，未验证同进程承压后的自然恢复。并发虚拟用户数不能直接等同在线人数。',
        '复现：运行 backend/tests/performance/run_week13.py，指定 JMeter 可执行文件及新的输出目录，再运行 build_week13_report.py。依赖和详细命令见测试目录 README。']:para(text)
    para('应用构建 SHA-256',heading);para(report['jar_sha256'],small)
    para('依据与资料',heading);para('《Week13 性能测试》第 28 页提交物、第 7 页后端指标、第 8–10 页测试类型及第 12–17 页性能指标。')
    para('https://jmeter.apache.org/download_jmeter.cgi',small);para('https://jmeter.apache.org/usermanual/generating-dashboard.html',small)
    def footer(canvas,doc):
        canvas.setFont('STSong-Light',8);canvas.setFillColor(colors.HexColor('#657781'));canvas.drawString(16*mm,12*mm,'潘多拉 / 本机性能测试 / 2026-12-17');canvas.drawRightString(194*mm,12*mm,str(doc.page))
    SimpleDocTemplate(str(output/'性能测试报告.pdf'),pagesize=(210*mm,297*mm),rightMargin=16*mm,leftMargin=16*mm,topMargin=16*mm,bottomMargin=20*mm,title='潘多拉性能测试报告',author='项目性能测试').build(story,onFirstPage=footer,onLaterPages=footer)
    print('Reports generated:',output,flush=True)


if __name__=='__main__':main()
