#!/usr/bin/env python3
"""Offline, isolated profile build; leaves the product Android project untouched."""
import hashlib
import argparse
import copy
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import zipfile

ROOT=Path(__file__).resolve().parents[2]
SOURCE=ROOT/'flutter'
OUT=ROOT/'output/flutter-performance'
STAGE=OUT/'profile-project'
SDK=Path('/Users/aoxiang/flutter-sdk')


def main():
    parser=argparse.ArgumentParser();parser.add_argument('--fetch-missing',action='store_true')
    args=parser.parse_args()
    STAGE.mkdir(parents=True,exist_ok=True)
    def ignore(directory,names):
        return [n for n in names if n in {'build','.gradle','.cxx'} or re.search(r' [23](?:\.|$)',n)]
    shutil.copytree(SOURCE/'android',STAGE/'android',dirs_exist_ok=True,ignore=ignore)
    for name in ['pubspec.yaml','pubspec.lock','analysis_options.yaml','.metadata']:
        shutil.copy2(SOURCE/name,STAGE/name)
    for name in ['lib','assets','integration_test','test_driver']:
        p=STAGE/name
        if not p.exists():p.symlink_to(SOURCE/name,target_is_directory=True)
    (STAGE/'.dart_tool').mkdir(exist_ok=True)
    shutil.copy2(SOURCE/'.dart_tool/package_config.json',STAGE/'.dart_tool/package_config.json')
    # The old temporary package cache was emptied; the same locked packages are
    # already present in the user's normal pub.dev cache. Only staging origins change.
    staged_lock=STAGE/'pubspec.lock'
    staged_lock.write_text(staged_lock.read_text().replace('https://pub.flutter-io.cn','https://pub.dev'))
    env=dict(os.environ,PUB_CACHE=str(Path.home()/'.pub-cache'),PUB_HOSTED_URL='https://pub.dev',
             JAVA_HOME='/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home',
             ANDROID_HOME='/Users/aoxiang/android-sdk-real',FLUTTER_SUPPRESS_ANALYTICS='true')
    pub_flags=['--enforce-lockfile'] if args.fetch_missing else ['--offline']
    subprocess.run([str(SDK/'bin/flutter'),'--no-version-check','--suppress-analytics','pub','get',*pub_flags],cwd=STAGE,env=env,check=True)
    def versions(text):
        return {name:re.search(r'^    version: "([^"]+)"',body,re.M).group(1)
                for name,body in re.findall(r'^  (\w+):\n(.*?)(?=^  \w+:|\Z)',text,re.M|re.S)
                if re.search(r'^    version: "([^"]+)"',body,re.M)}
    assert versions((SOURCE/'pubspec.lock').read_text())==versions(staged_lock.read_text()),'Locked package versions changed'

    # Flutter's SDK already contains the exact profile engine and embedding classes.
    # Repackage these existing bytes into Maven's split jars without any download.
    engine=(SDK/'bin/cache/engine.stamp').read_text().strip()
    version='1.0.0-'+engine
    cached=SDK/'bin/cache/artifacts/engine/android-arm64-profile/flutter.jar'
    repository=STAGE/'profile-maven'
    manifest={'engine_revision':engine,'sdk_profile_jar_sha256':hashlib.sha256(cached.read_bytes()).hexdigest(),'artifacts':{}}
    with zipfile.ZipFile(cached) as original:
        for artifact,native in [('flutter_embedding_profile',False),('arm64_v8a_profile',True)]:
            directory=repository/'io/flutter'/artifact/version;directory.mkdir(parents=True,exist_ok=True)
            jar=directory/f'{artifact}-{version}.jar'
            with zipfile.ZipFile(jar,'w',zipfile.ZIP_DEFLATED) as target:
                count=0
                for info in original.infolist():
                    if info.is_dir() or info.filename.startswith('lib/')!=native:continue
                    target.writestr(copy.copy(info),original.read(info.filename));count+=1
            debug_artifact=artifact.replace('_profile','_debug')
            poms=list((Path.home()/'.gradle/caches/modules-2/files-2.1/io.flutter'/debug_artifact/version).rglob('*.pom'))
            if not poms:raise RuntimeError('Cached matching engine POM is unavailable: '+debug_artifact)
            (directory/f'{artifact}-{version}.pom').write_text(poms[0].read_text().replace(debug_artifact,artifact))
            with zipfile.ZipFile(jar) as target:
                for name in target.namelist():assert target.read(name)==original.read(name)
            manifest['artifacts'][artifact]={'entries':count,'sha256':hashlib.sha256(jar.read_bytes()).hexdigest()}
    (OUT/'profile-artifacts.json').write_text(json.dumps(manifest,indent=2)+'\n')
    root_build=STAGE/'android/build.gradle.kts'
    text=root_build.read_text().replace('repositories {',f'repositories {{\n        maven {{ url = uri("{repository}") }}',1)
    root_build.write_text(text)
    build=STAGE/'android/app/build.gradle.kts';text=build.read_text()
    text=text.replace('buildTypes {','buildTypes {\n        getByName("profile") {\n            applicationIdSuffix = ".performance"\n            versionNameSuffix = "-perf"\n            signingConfig = signingConfigs.getByName("debug")\n        }',1)
    text=text.replace('withBuildType("debug")','withBuildType("profile")')
    build.write_text(text)
    manifest_file=STAGE/'android/app/src/main/AndroidManifest.xml'
    manifest_file.write_text(manifest_file.read_text().replace('android:label="潘多拉"','android:label="潘多拉性能测试"'))
    import base64
    defines=base64.b64encode(b'API_BASE_URL=http://127.0.0.1:18241/api/v1').decode()
    gradles=list((Path.home()/'.gradle/wrapper/dists/gradle-9.3.1-all').glob('*/gradle-9.3.1/bin/gradle'))
    if not gradles:raise RuntimeError('The cached Gradle 9.3.1 distribution is unavailable')
    command=[str(gradles[0]),
        '--no-daemon','-Dorg.gradle.jvmargs=-Xmx3G -XX:MaxMetaspaceSize=1G',
        '-Pandroid.builder.sdkDownload=false','-Ptarget-platform=android-arm64',
        '-Ptarget=integration_test/android_performance_test.dart','-Pdart-defines='+defines,'assembleProfile']
    if not args.fetch_missing:command.insert(1,'--offline')
    subprocess.run(command,cwd=STAGE/'android',env=env,check=True)
    apk=STAGE/'build/app/outputs/apk/profile/app-profile.apk'
    assert apk.exists(),apk
    shutil.copy2(apk,OUT/'pandora-performance-profile.apk')
    print('PROFILE APK SHA256',hashlib.sha256(apk.read_bytes()).hexdigest(),flush=True)


if __name__=='__main__':main()
