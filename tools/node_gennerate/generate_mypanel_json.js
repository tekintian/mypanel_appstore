#!/usr/bin/env node

/**
 * Generate mypanel.json from appstore/apps directory
 *
 * This script scans all app directories, reads their metadata,
 * and generates a mypanel.json file compatible with MyPanel.
 *
 * Usage:
 *   node generate_mypanel_json.js [appstore_dir]
 *
 * Default appstore_dir: ../appstore
 */

const fs = require('fs');
const path = require('path');
const yaml = require('js-yaml');

// 配置路径
// const APPSTORE_DIR = process.argv[2] || path.join(__dirname, '../../../', 'appstore');
// const OUTPUT_FILE = path.join(APPSTORE_DIR, 'mypanel.json');

// ===================== 核心路径配置（已按你的目录写死）=====================
const SCRIPT_DIR = __dirname;
const APPSTORE_DIR = path.join(SCRIPT_DIR, '../../'); // 自动定位到 appstore/
const OUTPUT_FILE = path.join(APPSTORE_DIR, 'mypanel.json'); // 输出到 appstore/mypanel.json
// ======================================================================

/**
 * 加载根目录 data.yaml 标签定义
 */
function loadDataYaml() {
    try {
        const dataYamlPath = path.join(APPSTORE_DIR, 'data.yaml');
        if (!fs.existsSync(dataYamlPath)) {
            console.warn('⚠️ Warning: data.yaml not found, using empty tags');
            return { tags: [] };
        }
        return yaml.load(fs.readFileSync(dataYamlPath, 'utf8')) || { tags: [] };
    } catch (e) {
        console.warn('⚠️ Warning: Failed to parse data.yaml:', e.message);
        return { tags: [] };
    }
}

/**
 * 读取单个应用的 data.yml
 */
function readAppDataYml(appDir) {
    try {
        const dataYmlPath = path.join(appDir, 'data.yml');
        if (!fs.existsSync(dataYmlPath)) return {};
        return yaml.load(fs.readFileSync(dataYmlPath, 'utf8')) || {};
    } catch (e) {
        console.warn(`  ⚠️ Failed to parse data.yml: ${e.message}`);
        return {};
    }
}

/**
 * 读取 docker-compose.yml 内容
 */
function readDockerCompose(appDir) {
    try {
        const composePath = path.join(appDir, 'docker-compose.yml');
        if (!fs.existsSync(composePath)) return null;
        return fs.readFileSync(composePath, 'utf8');
    } catch {
        return null;
    }
}

/**
 * 将 logo.png 转为 base64
 */
function getAppIcon(appDir) {
    try {
        const logoPath = path.join(appDir, 'logo.png');
        if (!fs.existsSync(logoPath)) return '';
        const logoData = fs.readFileSync(logoPath);
        return `data:image/png;base64,${logoData.toString('base64')}`;
    } catch {
        console.warn('  ⚠️ Failed to read logo.png');
        return '';
    }
}

/**
 * 获取应用所有版本
 */
function getAppVersions(appDir) {
    const versions = [];
    const entries = fs.readdirSync(appDir, { withFileTypes: true });

    for (const entry of entries) {
        if (!entry.isDirectory()) continue;

        const versionName = entry.name;

        // Skip non-version directories
        if (versionName === 'README.md' || versionName === 'README_en.md' ||
            versionName === 'data.yml' || versionName.endsWith('.png') ||
            versionName.endsWith('.jpg') || versionName.startsWith('.')) {
            continue;
        }

        // Enhanced version matching to support various formats:
        // - Standard: 1.27, 1.27.1, v1.27, v3.9.6
        // - Date-based: 2024-11-07, 20240210
        // - Single digit: 5, 7, 8
        // - With suffix: 2017-latest, 240915-ce, 13-master, 1.27.1.2-5-1-focal
        // Order matters: try more specific patterns first
        const isStandardVersion = /^(v?\d+\.\d+\.\d+.*|v?\d+\.\d+.*|\d{4}-\d{2}-\d{2}|\d{8}|\d+-[\w\-]+|\d+)$/.test(versionName);
        const isSpecialVersion = versionName === 'latest' || versionName === 'beta' ||
                                versionName.includes('latest') || versionName.includes('master') ||
                                versionName.includes('slave');

        if (!isStandardVersion && !isSpecialVersion) continue;

        const versionDir = path.join(appDir, versionName);
        const dataYml = readAppDataYml(versionDir);
        const dockerCompose = readDockerCompose(versionDir);

        if (!dockerCompose) continue;

        versions.push({
            name: versionName,
            lastModified: Math.floor(fs.statSync(versionDir).mtimeMs / 1000),
            appForm: dataYml.formFields || dataYml.additionalProperties?.formFields || [],
            downloadCallBackUrl: dataYml.downloadCallBackUrl || ''
        });
    }

    // Sort: latest first, then version descending
    return versions.sort((a, b) => {
        if (a.name === 'latest') return true;
        if (b.name === 'latest') return false;

        const pa = a.name.split('.').map(Number);
        const pb = b.name.split('.').map(Number);
        for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
            const na = pa[i] || 0;
            const nb = pb[i] || 0;
            if (na !== nb) return nb - na;
        }
        return 0;
    });
}

/**
 * 处理单个应用
 */
function processApp(appName) {
    const appDir = path.join(APPSTORE_DIR, 'apps', appName);
    if (!fs.existsSync(appDir)) {
        console.warn(`⚠️ App directory not found: ${appName}`);
        return null;
    }

    const dataYml = readAppDataYml(appDir);
    const versions = getAppVersions(appDir);
    const icon = getAppIcon(appDir);

    if (versions.length === 0) {
        console.warn(`  ⚠️ No valid versions for ${appName}, skipped`);
        return null;
    }

    const appProp = dataYml.additionalProperties || dataYml;

    // Handle readMe: Try README.md first, then fallback to data.yml
    let readMe = '';
    try {
        const readmePath = path.join(appDir, 'README.md');
        if (fs.existsSync(readmePath)) {
            readMe = fs.readFileSync(readmePath, 'utf8');
        } else {
            const readmeEnPath = path.join(appDir, 'README_en.md');
            if (fs.existsSync(readmeEnPath)) {
                readMe = fs.readFileSync(readmeEnPath, 'utf8');
            }
        }
    } catch (e) {
        console.warn(`  ⚠️ Failed to read README for ${appName}: ${e.message}`);
    }

    // Fallback to data.yml if README file not found
    if (!readMe) {
        readMe = appProp.readMe || appProp.readme || '';
    }

    // Handle tags with fallback logic (same as Go version)
    let tags = appProp.tags || [];
    if (!Array.isArray(tags) || tags.length === 0) {
        // Fallback to top-level tags from data.yml
        tags = dataYml.tags || [];
    }
    // Ensure tags is always an array of strings
    if (!Array.isArray(tags)) {
        tags = [];
    }

    const appDefine = {
        icon,
        name: appName,
        readMe: readMe,
        lastModified: Math.floor(fs.statSync(appDir).mtimeMs / 1000),
        additionalProperties: {
            name: appProp.name || appName,
            type: appProp.type || 'website',
            key: appProp.key || appName,
            tags: tags,
            shortDescZh: appProp.shortDescZh || appProp.short_desc_zh || dataYml.shortDescZh || '',
            shortDescEn: appProp.shortDescEn || appProp.short_desc_en || dataYml.shortDescEn || '',
            description: {
                zh: appProp.description?.zh || dataYml.description?.zh || '',
                en: appProp.description?.en || dataYml.description?.en || ''
            },
            required: appProp.required || [],
            crossVersionUpdate: appProp.crossVersionUpdate !== false,
            limit: appProp.limit || 0,
            recommend: appProp.recommend || 9999,
            website: appProp.website || '',
            github: appProp.github || '',
            document: appProp.document || '',
            architectures: appProp.architectures || ['amd64', 'arm64'],
            memoryRequired: appProp.memoryRequired || 0,
            gpuSupport: appProp.gpuSupport || false,
            version: appProp.version || 1.0,
            deprecated: appProp.deprecated || false,
            batchInstallSupport: appProp.batchInstallSupport || false
        },
        versions
    };

    console.log(`  ✅ ${appName} (${versions.length} versions)`);
    return appDefine;
}

/**
 * 主函数
 */
function generateMyPanelJson() {
    console.log('🚀 Generating mypanel.json...');
    console.log(`📂 Appstore directory: ${APPSTORE_DIR}\n`);

    // 校验目录
    if (!fs.existsSync(APPSTORE_DIR)) {
        console.error(`❌ Error: Appstore directory not found: ${APPSTORE_DIR}`);
        process.exit(1);
    }

    const appsDir = path.join(APPSTORE_DIR, 'apps');
    if (!fs.existsSync(appsDir)) {
        console.error('❌ Error: apps/ directory not found');
        process.exit(1);
    }

    // 读取应用列表
    const appNames = fs.readdirSync(appsDir, { withFileTypes: true })
        .filter(e => e.isDirectory())
        .map(e => e.name);

    console.log(`🔍 Found ${appNames.length} apps`);
    console.log('----------------------------------');

    // 批量处理
    const apps = [];
    for (const name of appNames) {
        const app = processApp(name);
        if (app) apps.push(app);
    }

    console.log('----------------------------------');
    console.log(`✅ Successfully processed: ${apps.length} apps`);

    // 生成最终 JSON
    const mypanelJson = {
        valid: true,
        violations: [],
        lastModified: Math.floor(Date.now() / 1000),
        apps,
        additionalProperties: {
            version: '1.0.0',
            // 历史缺陷修复: 曾 ...loadDataYaml() 平铺整个根 data.yaml, 标签数组被埋在
            // additionalProperties.additionalProperties.tags 双层之下, 面板 SyncTags
            // 解析不出 → 标签从未同步。归一为直接输出 tags 数组(与 Go 生成器对齐)。
            tags: loadDataYaml().additionalProperties?.tags || []
        }
    };

    // 写入文件
    fs.writeFileSync(OUTPUT_FILE, JSON.stringify(mypanelJson, null, 2), 'utf8');
    const size = (fs.statSync(OUTPUT_FILE).size / 1024 / 1024).toFixed(2);

    console.log(`\n🎉 Generated: ${OUTPUT_FILE}`);
    console.log(`📦 File size: ${size} MB`);
}

// 启动
try {
    generateMyPanelJson();
} catch (e) {
    console.error('\n❌ Fatal error:', e.message);
    console.error(e.stack);
    process.exit(1);
}
