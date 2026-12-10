构建命令 & 脚本位置
# 一键构建全部 13 个版本
cd appstore
bash test_build_php_alpine.sh

# 只构建某个版本或分支
bash test_build_php_alpine.sh 8.4.28   # 指定版本
bash test_build_php_alpine.sh 7        # 指定分支

# 带自定义扩展构建
PHP_EXTENSIONS=opcache,redis bash test_build_php_alpine.sh 8.4.28

# 切换 GHCR 代理
GHCR_PROXY=gh-proxy.com/ bash test_build_php_alpine.sh


