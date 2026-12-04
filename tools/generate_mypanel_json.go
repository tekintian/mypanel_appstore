package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"gopkg.in/yaml.v3"
)

type MyPanelJson struct {
	Valid                bool            `json:"valid"`
	Violations           []string        `json:"violations"`
	LastModified         int64           `json:"lastModified"`
	Apps                 []AppDefine     `json:"apps"`
	AdditionalProperties ExtraProperties `json:"additionalProperties"`
}

type ExtraProperties struct {
	Version string      `json:"version"`
	Tags    interface{} `json:"tags,omitempty"`
}

type AppDefine struct {
	Icon                 string       `json:"icon"`
	Name                 string       `json:"name"`
	ReadMe               string       `json:"readMe"`
	LastModified         int64        `json:"lastModified"`
	AdditionalProperties AppProperty  `json:"additionalProperties"`
	Versions             []AppVersion `json:"versions"`
}

type AppProperty struct {
	Name                string      `json:"name"`
	Type                string      `json:"type"`
	Key                 string      `json:"key"`
	Tags                []string    `json:"tags"`
	ShortDescZh         string      `json:"shortDescZh"`
	ShortDescEn         string      `json:"shortDescEn"`
	Description         Description `json:"description"`
	Required            []string    `json:"required"`
	CrossVersionUpdate  bool        `json:"crossVersionUpdate"`
	Limit               int         `json:"limit"`
	Recommend           int         `json:"recommend"`
	Website             string      `json:"website"`
	Github              string      `json:"github"`
	Document            string      `json:"document"`
	Architectures       []string    `json:"architectures"`
	MemoryRequired      int         `json:"memoryRequired"`
	GpuSupport          bool        `json:"gpuSupport"`
	Version             float64     `json:"version"`
	Deprecated          bool        `json:"deprecated"`
	BatchInstallSupport bool        `json:"batchInstallSupport"`
}

type Description struct {
	Zh string `json:"zh"`
	En string `json:"en"`
}

type AppVersion struct {
	Name                string      `json:"name"`
	LastModified        int64       `json:"lastModified"`
	AppForm             interface{} `json:"appForm"`
	DownloadCallBackUrl string      `json:"downloadCallBackUrl"`
}

// 完整适配你的 data.yml 结构
type DataYml struct {
	AdditionalProperties map[string]interface{} `yaml:"additionalProperties"`
	FormFields           interface{}            `yaml:"formFields"`
	DownloadCallBackUrl  string                 `yaml:"downloadCallBackUrl"`
	ReadMe               string                 `yaml:"readMe"`
	Readme               string                 `yaml:"readme"`
	Name                 string                 `yaml:"name"`
	Title                string                 `yaml:"title"`
	Description          string                 `yaml:"description"`
	Tags                 []string               `yaml:"tags"`
}

func main() {
	appstoreDir, _ := filepath.Abs("../")
	if len(os.Args) > 1 {
		appstoreDir = os.Args[1]
	}

	outputFile := filepath.Join(appstoreDir, "mypanel.json")

	fmt.Println("Generating mypanel.json...")
	fmt.Printf("Appstore directory: %s\n\n", appstoreDir)

	if _, err := os.Stat(appstoreDir); os.IsNotExist(err) {
		fmt.Fprintf(os.Stderr, "Error: Appstore directory not found: %s\n", appstoreDir)
		os.Exit(1)
	}

	dataYamlContent := loadDataYaml(appstoreDir)
	appsDir := filepath.Join(appstoreDir, "apps")
	if _, err := os.Stat(appsDir); os.IsNotExist(err) {
		fmt.Fprintf(os.Stderr, "Error: apps/ directory not found\n")
		os.Exit(1)
	}

	entries, err := os.ReadDir(appsDir)
	if err != nil {
		fmt.Fprintf(os.Stderr, "Error reading apps: %v\n", err)
		os.Exit(1)
	}

	var appNames []string
	for _, entry := range entries {
		if entry.IsDir() {
			appNames = append(appNames, entry.Name())
		}
	}

	fmt.Printf("Found %d apps\n\n", len(appNames))

	var apps []AppDefine
	for _, appName := range appNames {
		appDefine := processApp(appsDir, appName)
		if appDefine != nil {
			apps = append(apps, *appDefine)
		}
	}

	fmt.Printf("\nSuccessfully processed %d apps\n", len(apps))

	mypanelJson := MyPanelJson{
		Valid:        true,
		Violations:   []string{},
		LastModified: time.Now().Unix(),
		Apps:         apps,
		AdditionalProperties: ExtraProperties{
			Version: "1.0.0",
			Tags:    extractRootTags(dataYamlContent),
		},
	}

	// 去 HTML 转义: json.MarshalIndent 默认把 <>& 编码为 \u003c\u003e\u0026,
	// 与 132010c 确立的 mypanel.json 格式谱系(保留原文可读)不符。
	// 用 Encoder.SetEscapeHTML(false) + SetIndent 等价输出, 并剥离 Encoder
	// 追加的末尾换行, 保持与 MarshalIndent 完全同谱系(无尾换行)。
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	_ = enc.Encode(mypanelJson)
	jsonData := bytes.TrimSuffix(buf.Bytes(), []byte("\n"))
	_ = os.WriteFile(outputFile, jsonData, 0644)

	fileInfo, _ := os.Stat(outputFile)
	size := float64(fileInfo.Size()) / 1024 / 1024
	fmt.Printf("\nGenerated: %s (%.2f MB)\n", outputFile, size)
}

func loadDataYaml(appstoreDir string) interface{} {
	path := filepath.Join(appstoreDir, "data.yaml")
	data, err := os.ReadFile(path)
	if err != nil {
		fmt.Println("Warning: data.yaml not found")
		return map[string]interface{}{"additionalProperties": map[string]interface{}{"tags": []interface{}{}}}
	}

	var result interface{}
	_ = yaml.Unmarshal(data, &result)
	return result
}

// extractRootTags 从根 data.yaml 提取全局标签数组。
//
// 根 data.yaml 结构: {name, title, additionalProperties: {tags: [...]}}。
// 历史缺陷: Tags 曾直接赋整个 dataYamlContent, 输出的 mypanel.json 里标签数组
// 被埋在 additionalProperties.tags.additionalProperties.tags 双层之下, 面板
// SyncTags 只剥一层 → 标签从未同步成功(应用商店分类侧栏恒空)。此处归一为
// 直接输出 tags 数组, 与 agent 的 []interface{} 解析分支对齐。
func extractRootTags(dataYamlContent interface{}) interface{} {
	root, ok := dataYamlContent.(map[string]interface{})
	if !ok {
		return []interface{}{}
	}
	ap, ok := root["additionalProperties"].(map[string]interface{})
	if !ok {
		return []interface{}{}
	}
	if tags, ok := ap["tags"].([]interface{}); ok && tags != nil {
		return tags
	}
	return []interface{}{}
}

func readAppDataYml(appDir string) DataYml {
	path := filepath.Join(appDir, "data.yml")
	data, err := os.ReadFile(path)
	if err != nil {
		return DataYml{}
	}

	var yml DataYml
	_ = yaml.Unmarshal(data, &yml)
	return yml
}

func getAppIcon(appDir string) string {
	path := filepath.Join(appDir, "logo.png")
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return "data:image/png;base64," + base64.StdEncoding.EncodeToString(data)
}

// 版本目录正则：支持 v3.9.6 / V1.0 / 2.1
var versionReg = regexp.MustCompile(`^[vV]?\d+\.\d+`)

// ********************************************************************************
// 🔥 100% 完全复制你的 Node.js 原版逻辑 🔥
// 规则：目录名 以 数字.数字 开头    或者    等于 latest
// ********************************************************************************
func getAppVersions(appDir string) []AppVersion {
	entries, _ := os.ReadDir(appDir)
	var versions []AppVersion

	// Enhanced version matching to support various formats:
	// - Standard: 1.27, 1.27.1, v1.27, v3.9.6
	// - Date-based: 2024-11-07, 20240210
	// - Single digit: 5, 7, 8
	// - With suffix: 2017-latest, 240915-ce, 13-master, 1.27.1.2-5-1-focal
	// Order matters: try more specific patterns first
	regVersionPrefix := regexp.MustCompile(`^(v?\d+\.\d+\.\d+.*|v?\d+\.\d+.*|\d{4}-\d{2}-\d{2}|\d{8}|\d+-[\w\-]+|\d+)$`)

	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		versionName := entry.Name()

		// Skip non-version directories (README, data.yml, logo.png, etc.)
		if versionName == "README.md" || versionName == "README_en.md" ||
			versionName == "data.yml" || strings.HasSuffix(versionName, ".png") ||
			strings.HasSuffix(versionName, ".jpg") || strings.HasPrefix(versionName, ".") {
			continue
		}

		// Match version patterns or special keywords
		matchVer := regVersionPrefix.MatchString(versionName)
		matchSpecial := versionName == "latest" || versionName == "beta" ||
			strings.Contains(versionName, "latest") || strings.Contains(versionName, "master") ||
			strings.Contains(versionName, "slave")

		if !matchVer && !matchSpecial {
			continue
		}

		verDir := filepath.Join(appDir, versionName)
		composePath := filepath.Join(verDir, "docker-compose.yml")
		if _, err := os.Stat(composePath); os.IsNotExist(err) {
			continue
		}

		yml := readAppDataYml(verDir)
		info, _ := os.Stat(verDir)

		// Try to get formFields from additionalProperties first, then fallback to top-level
		var form interface{}
		if ap, ok := yml.AdditionalProperties["formFields"]; ok {
			form = ap
		} else if yml.FormFields != nil {
			form = yml.FormFields
		}
		if form == nil {
			form = []interface{}{}
		}

		versions = append(versions, AppVersion{
			Name:                versionName,
			LastModified:        info.ModTime().Unix(),
			AppForm:             form,
			DownloadCallBackUrl: yml.DownloadCallBackUrl,
		})
	}

	// 排序：latest 置顶 + 版本降序
	sort.Slice(versions, func(i, j int) bool {
		a := versions[i].Name
		b := versions[j].Name
		if a == "latest" {
			return true
		}
		if b == "latest" {
			return false
		}

		trim := func(s string) string {
			return strings.TrimPrefix(strings.ToLower(s), "v")
		}
		sa := trim(a)
		sb := trim(b)
		pa := strings.Split(sa, ".")
		pb := strings.Split(sb, ".")

		for idx := 0; idx < len(pa) && idx < len(pb); idx++ {
			na, _ := strconv.Atoi(pa[idx])
			nb, _ := strconv.Atoi(pb[idx])
			if na != nb {
				return na > nb
			}
		}
		return false
	})

	return versions
}

// 排序函数：和 Node 版逻辑完全一致
func compareVersion(a, b string) bool {
	// 优先 latest 排最前
	if a == "latest" {
		return true
	}
	if b == "latest" {
		return false
	}

	stripV := func(s string) string {
		return strings.TrimPrefix(strings.ToLower(s), "v")
	}
	va := stripV(a)
	vb := stripV(b)

	partsA := strings.Split(va, ".")
	partsB := strings.Split(vb, ".")

	maxLen := len(partsA)
	if len(partsB) > maxLen {
		maxLen = len(partsB)
	}

	for i := 0; i < maxLen; i++ {
		na := 0
		if i < len(partsA) {
			na, _ = strconv.Atoi(partsA[i])
		}
		nb := 0
		if i < len(partsB) {
			nb, _ = strconv.Atoi(partsB[i])
		}
		if na != nb {
			return na > nb
		}
	}
	return false
}

// 工具函数：安全获取 map 字符串
func getStr(m map[string]interface{}, key string) string {
	if v, ok := m[key].(string); ok {
		return v
	}
	return ""
}

// 工具函数：安全获取 map 数组
func getStrSlice(m map[string]interface{}, key string) []string {
	if v, ok := m[key].([]string); ok {
		return v
	}
	// Handle []interface{} from YAML parsing
	if v, ok := m[key].([]interface{}); ok {
		result := make([]string, 0, len(v))
		for _, item := range v {
			if str, ok := item.(string); ok {
				result = append(result, str)
			}
		}
		return result
	}
	return []string{}
}

// 工具函数：安全获取 map 布尔值
func getBool(m map[string]interface{}, key string) bool {
	if v, ok := m[key].(bool); ok {
		return v
	}
	return false
}

// 工具函数：安全获取 map 数字
func getInt(m map[string]interface{}, key string) int {
	if v, ok := m[key].(int); ok {
		return v
	}
	if v, ok := m[key].(float64); ok {
		return int(v)
	}
	return 0
}

func processApp(appsDir, appName string) *AppDefine {
	appDir := filepath.Join(appsDir, appName)
	if _, err := os.Stat(appDir); os.IsNotExist(err) {
		fmt.Printf("Warning: %s not found\n", appDir)
		return nil
	}

	yml := readAppDataYml(appDir)
	versions := getAppVersions(appDir)
	if len(versions) == 0 {
		fmt.Printf("  Warning: %s no valid versions\n", appName)
		return nil
	}

	icon := getAppIcon(appDir)
	info, _ := os.Stat(appDir)

	prop := AppProperty{}
	ap := yml.AdditionalProperties

	// 基础字段
	prop.Key = getStr(ap, "key")
	if prop.Key == "" {
		prop.Key = appName
	}
	prop.Name = getStr(ap, "name")
	if prop.Name == "" {
		prop.Name = appName
	}
	prop.Type = getStr(ap, "type")
	if prop.Type == "" {
		prop.Type = "website"
	}

	// ✅ 核心修复：shortDescZh / shortDescEn
	prop.ShortDescZh = getStr(ap, "shortDescZh")
	prop.ShortDescEn = getStr(ap, "shortDescEn")

	// If shortDesc is empty, try to extract from description or README
	if prop.ShortDescZh == "" || prop.ShortDescEn == "" {
		// Try to extract from description field
		if desc, ok := ap["description"].(map[string]interface{}); ok {
			if prop.ShortDescZh == "" {
				if zh, ok := desc["zh"].(string); ok && zh != "" {
					if len(zh) <= 100 {
						prop.ShortDescZh = zh
					} else {
						prop.ShortDescZh = zh[:97] + "..."
					}
				}
			}
			if prop.ShortDescEn == "" {
				if en, ok := desc["en"].(string); ok && en != "" {
					if len(en) <= 100 {
						prop.ShortDescEn = en
					} else {
						prop.ShortDescEn = en[:97] + "..."
					}
				}
			}
		}

		// If still empty, try to extract from top-level fields in data.yml
		if (prop.ShortDescZh == "" || prop.ShortDescEn == "") && yml.Description != "" {
			if prop.ShortDescZh == "" {
				if len(yml.Description) <= 100 {
					prop.ShortDescZh = yml.Description
				} else {
					prop.ShortDescZh = yml.Description[:97] + "..."
				}
			}
			if prop.ShortDescEn == "" {
				if len(yml.Description) <= 100 {
					prop.ShortDescEn = yml.Description
				} else {
					prop.ShortDescEn = yml.Description[:97] + "..."
				}
			}
		}

		// Last resort: extract first meaningful line from README.md
		if prop.ShortDescEn == "" {
			readmePath := filepath.Join(appDir, "README.md")
			if content, err := os.ReadFile(readmePath); err == nil {
				lines := strings.Split(string(content), "\n")
				for _, line := range lines {
					line = strings.TrimSpace(line)
					if line != "" && !strings.HasPrefix(line, "#") &&
						!strings.HasPrefix(line, ">") && !strings.HasPrefix(line, "```") {
						if len(line) > 100 {
							prop.ShortDescEn = line[:97] + "..."
						} else {
							prop.ShortDescEn = line
						}
						break
					}
				}
			}
		}
		if prop.ShortDescZh == "" && prop.ShortDescEn != "" {
			prop.ShortDescZh = prop.ShortDescEn
		}
	}

	// ✅ 核心修复：多语言 description.zh / en
	if desc, ok := ap["description"].(map[string]interface{}); ok {
		prop.Description.Zh = getStr(desc, "zh")
		prop.Description.En = getStr(desc, "en")
	}

	// 其他字段
	prop.Tags = getStrSlice(ap, "tags")
	if len(prop.Tags) == 0 {
		prop.Tags = yml.Tags
	}
	prop.CrossVersionUpdate = getBool(ap, "crossVersionUpdate")
	if !prop.CrossVersionUpdate {
		prop.CrossVersionUpdate = true
	}
	prop.Limit = getInt(ap, "limit")
	prop.Recommend = getInt(ap, "recommend")
	if prop.Recommend == 0 {
		prop.Recommend = 9999
	}
	prop.BatchInstallSupport = getBool(ap, "batchInstallSupport")
	prop.Website = getStr(ap, "website")
	prop.Github = getStr(ap, "github")
	prop.Document = getStr(ap, "document")
	prop.Architectures = getStrSlice(ap, "architectures")
	if len(prop.Architectures) == 0 {
		prop.Architectures = []string{"amd64", "arm64"}
	}
	prop.MemoryRequired = getInt(ap, "memoryRequired")
	prop.GpuSupport = getBool(ap, "gpuSupport")
	prop.Deprecated = getBool(ap, "deprecated")

	// readMe: Try to read from README.md file first, then fallback to data.yml
	readMe := yml.ReadMe
	if readMe == "" {
		readMe = yml.Readme
	}

	// If still empty, try to read from README.md file
	if readMe == "" {
		readmePath := filepath.Join(appDir, "README.md")
		if content, err := os.ReadFile(readmePath); err == nil {
			readMe = string(content)
		} else {
			// Try README_en.md
			readmeEnPath := filepath.Join(appDir, "README_en.md")
			if content, err := os.ReadFile(readmeEnPath); err == nil {
				readMe = string(content)
			}
		}
	}

	return &AppDefine{
		Icon:                 icon,
		Name:                 appName,
		ReadMe:               readMe,
		LastModified:         info.ModTime().Unix(),
		AdditionalProperties: prop,
		Versions:             versions,
	}
}
