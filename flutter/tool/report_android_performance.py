#!/usr/bin/env python3
"""Summarize profile-mode FrameTiming and sampled Android process PSS."""
import argparse
import csv
from html import escape
import json
import math
import os
from pathlib import Path
import re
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


def percentile(values,q):return sorted(values)[max(0,math.ceil(len(values)*q)-1)]


def main():
    parser=argparse.ArgumentParser();parser.add_argument('run',type=Path);args=parser.parse_args()
    root=args.run;out=root.parent
    data=json.loads((root/'device-performance.json').read_text());device=json.loads((root/'device.json').read_text())
    cleanup=json.loads((root/'cleanup.json').read_text())
    assert data['device']['profile_mode'] and cleanup['fixture_cleaned'] and cleanup['test_package_removed']
    refresh=float(data['device']['display_refresh_rate_hz']);budget=1000/refresh if refresh>0 else None
    frames=[];rows=[]
    for name,items in data['raw_frames'].items():
        assert items,name
        build=[r['build_us']/1000 for r in items];raster=[r['raster_us']/1000 for r in items]
        over60=sum(a>1000/60 or b>1000/60 for a,b in zip(build,raster))
        native_over=sum(a>budget or b>budget for a,b in zip(build,raster)) if budget else None
        rows.append({'scenario':name,'frames':len(items),'build_p95_ms':round(percentile(build,.95),3),
                     'raster_p95_ms':round(percentile(raster,.95),3),'build_max_ms':round(max(build),3),
                     'raster_max_ms':round(max(raster),3),'over_16_67ms_percent':round(over60/len(items)*100,3),
                     'over_reported_display_budget_percent':round(native_over/len(items)*100,3) if budget else None})
        frames.extend(dict(scenario=name,**item) for item in items)
    groups={}
    for action in data['actions']:groups.setdefault(action['action'],[]).append(action['elapsed_us']/1000)
    actions=[{'action':name,'samples':len(values),'p50_ms':round(statistics.median(values),2),
              'p95_ms':round(percentile(values,.95),2),'max_ms':round(max(values),2)} for name,values in groups.items()]
    memory=[]
    for line in (root/'memory.jsonl').read_text().splitlines():
        sample=json.loads(line);raw=sample['raw_meminfo']
        match=re.search(r'TOTAL PSS:\s*(\d+)',raw) or re.search(r'^\s*TOTAL\s+(\d+)',raw,re.M)
        if match:memory.append({'timestamp':sample['timestamp'],'stage':sample['stage'],'pss_mb':int(match[1])/1024})
    assert memory,'No Android PSS samples'
    for filename,values in [('原始帧.csv',frames),('帧性能汇总.csv',rows),('交互就绪.csv',actions),('内存采样.csv',memory)]:
        with (out/filename).open('w') as handle:
            writer=csv.DictWriter(handle,values[0].keys());writer.writeheader();writer.writerows(values)
    figs=out/'figures';figs.mkdir(exist_ok=True)
    fig,axes=plt.subplots(1,2,figsize=(10,4),layout='constrained')
    x=list(range(len(rows)));labels=['Daily list','Navigation','Company calendar']
    axes[0].bar([v-.16 for v in x],[r['build_p95_ms'] for r in rows],width=.32,label='Build P95')
    axes[0].bar([v+.16 for v in x],[r['raster_p95_ms'] for r in rows],width=.32,label='Raster P95')
    axes[0].set_xticks(x,labels);axes[0].set_ylabel('Milliseconds')
    axes[0].axhline(1000/60,ls='--',color='#B76740',label='60Hz reference')
    if budget:axes[0].axhline(budget,ls=':',color='#146C80',label=f'Reported {refresh:g}Hz budget')
    axes[0].legend(fontsize=7)
    axes[1].plot([(r['timestamp']-memory[0]['timestamp'])/1000 for r in memory],[r['pss_mb'] for r in memory])
    axes[1].set_xlabel('Elapsed seconds');axes[1].set_ylabel('Android process PSS (MB)')
    for ax in axes:ax.grid(alpha=.2,axis='y')
    fig.savefig(figs/'android-profile.png',dpi=200);fig.savefig(figs/'android-profile.svg');plt.close(fig)
    summary={'device':device,'display':data['device'],'frames':rows,'actions':actions,
             'memory_samples':len(memory),'pss_boundary_max_mb':round(max(r['pss_mb'] for r in memory),2),
             'frame_budget_from_reported_display_ms':budget,'cleanup':cleanup}
    (out/'analysis.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n')
    limits=[
        '这是真实 Android 手机上的 profile 构建，断言 kProfileMode 为真。产品 Dart 页面和真实 API 沿用仓库实现，测试入口注入本机 HTTP 配置并采用独立应用标识。',
        '页面路由通过产品 GoRouter 驱动，滚动为 WidgetTester 合成手势。路由数据就绪耗时包含网络和组件状态，既不是人工触摸延迟，也不包括完整 Android 进程冷启动。',
        'daily_list_scroll 是一次完整滚动周期，包含预设 450 ms 稳定期；company_calendar_route 包含预设 3 秒等待。两项耗时不应当作纯滚动响应或页面首次可见延迟。',
        '每帧分别报告 build 和 raster；它们属于不同线程的流水线阶段，不能简单相加后当作单帧预算。totalSpan 包含排队与管线延迟，不直接等同帧丢失。',
        'CSV 以明示的 16.67 ms 或设备报告刷新率对应预算重新统计；SDK 原始 summary 的默认 kBuildBudget 为 16 ms，部分边界帧计数会有差异，不混用两种阈值。',
        f'设备报告刷新率 {refresh:.2f} Hz。报告同时列 16.67 ms 参考预算和设备报告刷新率对应预算的超预算比例；后者只依据一次刷新率读数，动态刷新率可能变化。这些比例不是 Android 系统实际丢帧率。',
        'PSS 只在场景开始前及结束后读取，避免 dumpsys meminfo 触发 GC 干扰帧测量。它包括 Dart/Java/native/graphics 等进程占用，不等同 Dart heap。边界最大值不是运行过程的实际峰值；短时变化不能证明泄漏或无泄漏。',
        'profile VM 服务和 integration_test 框架均有额外开销；这不是正式 release 包的内存基线。Android 厂商日志中的告警不直接视为 Flutter 测试失败，功能断言与帧指标分别检查。',
        '单台手机、单轮合成数据；USB 连接、设备电量、温度及其他系统负载会影响结果。没有将本机性能换算成其他机型或生产用户容量。',
        '夹具创建 256 名员工、1,200 条起始任务，额外 500 条当前账号日历任务及 500 条当日事项。测试期间不进行后台 JMeter 加压，本轮重点观察原生 UI 绘制与滚动。',
        '独立测试包、USB 端口映射、随机数据库和临时鉴权 CSV 均在结束后清理；手机原 App 和数据未清除，普通 8080 服务未切换。',
    ]
    header='| 场景 | 帧数 | Build P95 ms | Raster P95 ms | 超 16.67 ms 比例 |\n|---|---:|---:|---:|---:|\n'
    table=header+'\n'.join(f'| {r["scenario"]} | {r["frames"]} | {r["build_p95_ms"]} | {r["raster_p95_ms"]} | {r["over_16_67ms_percent"]}% |' for r in rows)
    intro=f'设备：{device["ro.product.manufacturer"]} {device["ro.product.model"]}，Android {device["ro.build.version.release"]} / API {device["ro.build.version.sdk"]}；profile 模式；边界 PSS 最大观测值 {summary["pss_boundary_max_mb"]} MB。'
    nav=next(r for r in rows if r['scenario']=='home_navigation_30_rounds')
    finding=f'页面切换阶段 Build P95 为 {nav["build_p95_ms"]:.2f} ms，超 16.67 ms 参考预算的帧占 {nav["over_16_67ms_percent"]:.2f}%。设备报告 {refresh:.2f} Hz，对应 {budget:.2f} ms；各场景的比较见下表。仅凭帧汇总不能定位到具体函数。'
    markdown='# Flutter Android 真机性能测试\n\n'+intro+'\n\n'+finding+'\n\n'+table+'\n\n![帧耗时与内存](figures/android-profile.png)\n\n## 范围与口径\n\n'+'\n\n'.join(limits)
    (out/'Flutter安卓真机性能报告.md').write_text(markdown+'\n')
    pdfmetrics.registerFont(UnicodeCIDFont('STSong-Light'))
    body=ParagraphStyle('body',fontName='STSong-Light',fontSize=10,leading=16,spaceAfter=9,wordWrap='CJK')
    title=ParagraphStyle('title',parent=body,fontSize=21,leading=29,spaceAfter=16,textColor=colors.HexColor('#146C80'))
    cell=ParagraphStyle('cell',parent=body,fontSize=8,leading=12,spaceAfter=0)
    story=[]
    def para(text,style=body):story.append(Paragraph(escape(str(text)),style))
    def tab(values,widths):
        t=Table([[Paragraph(escape(str(v)),cell) for v in row] for row in values],colWidths=widths,repeatRows=1)
        t.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#E6F0F2')),('VALIGN',(0,0),(-1,-1),'TOP'),('LINEBELOW',(0,0),(-1,-1),.3,colors.HexColor('#D6E1E5')),('TOPPADDING',(0,0),(-1,-1),6),('BOTTOMPADDING',(0,0),(-1,-1),6)]));story.append(t);story.append(Spacer(1,10))
    para('Flutter 安卓真机性能测试',title);para(intro);para(finding)
    tab([['场景','帧数','Build P95 ms','Raster P95 ms','超 16.67ms %'],*[[r['scenario'],r['frames'],r['build_p95_ms'],r['raster_p95_ms'],r['over_16_67ms_percent']] for r in rows]],[160,50,90,90,90])
    story.append(Image(str(figs/'android-profile.png'),width=480,height=192))
    story.append(PageBreak());para('就绪耗时与适用范围',title)
    tab([['交互','样本','P50 ms','P95 ms','最大 ms'],*[[r['action'],r['samples'],r['p50_ms'],r['p95_ms'],r['max_ms']] for r in actions]],[200,40,80,80,80])
    for text in limits:para(text)
    date=data['device']['business_date']
    def footer(c,doc):c.setFont('STSong-Light',8);c.drawString(16*mm,12*mm,'潘多拉 / Android profile / '+date);c.drawRightString(194*mm,12*mm,str(doc.page))
    SimpleDocTemplate(str(out/'Flutter安卓真机性能报告.pdf'),pagesize=(210*mm,297*mm),leftMargin=16*mm,rightMargin=16*mm,topMargin=16*mm,bottomMargin=20*mm,title='Flutter安卓真机性能测试',author='项目性能测试').build(story,onFirstPage=footer,onLaterPages=footer)
    print(json.dumps(summary,ensure_ascii=False))


if __name__=='__main__':main()
