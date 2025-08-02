#!/bin/bash

# JSH ERP Docker 构建和部署脚本
# 根据 ERP_DEPLOYMENT_GUIDE.md 方案设计

set -e

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 打印带颜色的消息
print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# 配置变量（请根据实际情况修改）
# 替换为你的镜像仓库地址，如：docker.io/username 或 registry.company.com
REGISTRY="bikeread2008"  
VERSION="1.0.2"
PROJECT_NAME="erp"

# 镜像名称
BACKEND_IMAGE="${REGISTRY}/${PROJECT_NAME}-backend"
FRONTEND_IMAGE="${REGISTRY}/${PROJECT_NAME}-frontend"

# 目录配置
BACKEND_DIR="jshERP-boot"
FRONTEND_DIR="jshERP-web"
DOCKER_DIR="docker"

# 显示配置信息
show_config() {
    print_info "==================================="
    print_info "JSH ERP 构建配置"
    print_info "==================================="
    print_info "镜像仓库: ${REGISTRY}"
    print_info "版本标签: ${VERSION}"
    print_info "后端镜像: ${BACKEND_IMAGE}:${VERSION}"
    print_info "前端镜像: ${FRONTEND_IMAGE}:${VERSION}"
    print_info "==================================="
}

# 检查依赖
check_dependencies() {
    print_info "检查构建依赖..."
    
    # 更兼容的Docker检查方式
    if ! docker --version >/dev/null 2>&1; then
        print_error "Docker 未安装或不在 PATH 中"
        exit 1
    fi
    
    print_success "Docker 已安装: $(docker --version)"
    
    if ! docker info >/dev/null 2>&1; then
        print_error "Docker 服务未运行"
        print_info "请确保Docker服务已启动"
        exit 1
    fi
    
    print_success "Docker 环境检查通过"
}

# 检查项目结构
check_project_structure() {
    print_info "检查项目结构..."
    
    if [ ! -d "${BACKEND_DIR}" ]; then
        print_error "后端目录不存在: ${BACKEND_DIR}"
        exit 1
    fi
    
    if [ ! -d "${FRONTEND_DIR}" ]; then
        print_error "前端目录不存在: ${FRONTEND_DIR}"
        exit 1
    fi
    
    if [ ! -f "${BACKEND_DIR}/pom.xml" ]; then
        print_error "后端 pom.xml 不存在"
        exit 1
    fi
    
    if [ ! -f "${FRONTEND_DIR}/package.json" ]; then
        print_error "前端 package.json 不存在"
        exit 1
    fi
    
    print_success "项目结构检查通过"
}

# 构建后端镜像
build_backend() {
    print_info "开始构建后端镜像..."
    
    cd "${BACKEND_DIR}"
    
    # 复制 Dockerfile
    cp "../${DOCKER_DIR}/backend/Dockerfile" .
    
    # 构建镜像
    docker build \
        --tag "${BACKEND_IMAGE}:${VERSION}" \
        --tag "${BACKEND_IMAGE}:latest" \
        --build-arg BUILDKIT_INLINE_CACHE=1 \
        --progress=plain \
        .
    
    # 清理临时文件
    rm -f Dockerfile
    
    cd ..
    
    print_success "后端镜像构建完成"
}

# 构建前端镜像
build_frontend() {
    print_info "开始构建前端镜像..."
    
    cd "${FRONTEND_DIR}"
    
    # 复制 Dockerfile
    cp "../${DOCKER_DIR}/frontend/Dockerfile" .
    
    # 检测并设置代理配置
    PROXY_ARGS=""
    if [ -n "${HTTP_PROXY:-}" ] || [ -n "${http_proxy:-}" ]; then
        # 获取代理地址，优先使用小写变量
        PROXY_URL="${http_proxy:-${HTTP_PROXY}}"
        print_info "检测到代理配置: $PROXY_URL"
        
        # 将127.0.0.1转换为host.docker.internal，但保持HTTP协议
        DOCKER_PROXY_URL=$(echo "$PROXY_URL" | sed 's/127\.0\.0\.1/host.docker.internal/g')
        
        PROXY_ARGS="--build-arg HTTP_PROXY=$DOCKER_PROXY_URL --build-arg HTTPS_PROXY=$DOCKER_PROXY_URL --build-arg NO_PROXY=${NO_PROXY:-localhost,127.0.0.1}"
        print_info "Docker构建代理参数: $PROXY_ARGS"
    fi
    
    # 构建镜像
    docker build \
        --tag "${FRONTEND_IMAGE}:${VERSION}" \
        --tag "${FRONTEND_IMAGE}:latest" \
        --network=host \
        --build-arg BUILDKIT_INLINE_CACHE=1 \
        --progress=plain \
        $PROXY_ARGS \
        .
    
    # 清理临时文件
    rm -f Dockerfile
    
    cd ..
    
    print_success "前端镜像构建完成"
}

# 推送镜像
push_images() {
    print_info "开始推送镜像到仓库..."
    
    # 登录Docker Hub
    print_info "登录Docker Hub..."
    echo "dckr_pat_ouuBTFnKmjHF7FsZoBlnF6XOdMs" | docker login -u bikeread2008 --password-stdin
    
    # 推送后端镜像
    print_info "推送后端镜像..."
    docker push "${BACKEND_IMAGE}:${VERSION}"
    docker push "${BACKEND_IMAGE}:latest"
    
    # 推送前端镜像
    print_info "推送前端镜像..."
    docker push "${FRONTEND_IMAGE}:${VERSION}"
    docker push "${FRONTEND_IMAGE}:latest"
    
    print_success "所有镜像推送完成"
}

# 生成部署配置
generate_deploy_config() {
    print_info "生成部署配置文件..."
    
    # 创建 docker-compose.yml 模板
    cat > docker-compose.yml << EOF
version: '3.8'

services:
  # MySQL数据库
  mysql:
    image: mysql:5.7
    container_name: erp-mysql
    restart: unless-stopped
    environment:
      MYSQL_ROOT_PASSWORD: erp_root_2024
      MYSQL_DATABASE: jsh_erp
      MYSQL_USER: erp_user
      MYSQL_PASSWORD: erp_pass_2024
    ports:
      - "3307:3306"
    volumes:
      - mysql_data:/var/lib/mysql
    networks:
      - erp-network
    command: --character-set-server=utf8mb4 --collation-server=utf8mb4_unicode_ci

  # Redis缓存
  redis:
    image: redis:6-alpine
    container_name: erp-redis
    restart: unless-stopped
    ports:
      - "6380:6379"
    volumes:
      - redis_data:/data
    networks:
      - erp-network
    command: redis-server --requirepass redis_pass_2024

  # 后端服务
  backend:
    image: ${BACKEND_IMAGE}:latest
    container_name: erp-backend
    restart: unless-stopped
    ports:
      - "9999:9999"
    environment:
      SPRING_DATASOURCE_URL: jdbc:mysql://mysql:3306/jsh_erp?useUnicode=true&characterEncoding=utf8&useSSL=false&serverTimezone=Asia/Shanghai
      SPRING_DATASOURCE_USERNAME: erp_user
      SPRING_DATASOURCE_PASSWORD: erp_pass_2024
      SPRING_REDIS_HOST: redis
      SPRING_REDIS_PORT: 6379
      SPRING_REDIS_PASSWORD: redis_pass_2024
    volumes:
      - backend_logs:/app/logs
      - backend_upload:/opt/jshERP/upload
    networks:
      - erp-network
    depends_on:
      - mysql
      - redis

  # 前端服务
  frontend:
    image: ${FRONTEND_IMAGE}:latest
    container_name: erp-frontend
    restart: unless-stopped
    ports:
      - "8080:80"
    networks:
      - erp-network

  # ERP专用Nginx (支持HTTPS)
  nginx:
    image: nginx:alpine
    container_name: erp-nginx
    restart: unless-stopped
    ports:
      - "8081:8081"     # HTTP (重定向到HTTPS) 
      - "9443:8443"     # HTTPS (外部9443端口映射到容器内8443端口)
    volumes:
      - ./nginx.conf:/etc/nginx/nginx.conf:ro
      - /app/dify/docker/volumes/certbot/conf:/etc/letsencrypt:ro
      - /app/dify/docker/volumes/certbot/www:/var/www/certbot:ro
    networks:
      - erp-network
    depends_on:
      - frontend
      - backend

networks:
  erp-network:
    driver: bridge
    ipam:
      config:
        - subnet: 172.30.0.0/16

volumes:
  mysql_data:
  redis_data:
  backend_logs:
  backend_upload:
EOF



    print_success "部署配置文件生成完成"
    print_warning "请记得："
    print_warning "1. 修改 docker-compose.yml 中的镜像地址为你的实际仓库地址"
    print_warning "2. 根据需要调整环境变量和密码"
    print_warning "3. 手动执行数据库初始化（导入 jsh_erp.sql）"
}

# 显示部署说明
show_deploy_instructions() {
    print_info "==================================="
    print_info "部署说明"
    print_info "==================================="
    print_info "1. 将以下文件上传到服务器 /app/jsh-erp/ 目录："
    print_info "   - docker-compose.yml"
    print_info "   - nginx.conf (从 ERP_DEPLOYMENT_GUIDE.md 复制)"
    print_info ""
    print_info "2. 在服务器上执行部署："
    print_info "   cd /app/jsh-erp"
    print_info "   docker compose up -d"
    print_info ""
    print_info "3. 手动执行数据库初始化："
    print_info "   docker compose exec mysql mysql -u root -perp_root_2024"
    print_info "   然后导入你的 jsh_erp.sql 文件"
    print_info ""
    print_info "4. 访问系统："
    print_info "   HTTPS: https://erp.llszone.com:9443"
    print_info "   HTTP:  http://erp.llszone.com:8081 (自动跳转HTTPS)"
    print_info ""
    print_info "5. 默认登录："
    print_info "   用户名: admin"
    print_info "   密码:   123456"
    print_info "==================================="
}

# 清理构建缓存
cleanup() {
    print_info "清理构建缓存..."
    docker builder prune -f --filter type=exec.cachemount
    docker system prune -f --filter label=stage=builder
    print_success "清理完成"
}

# 主函数
main() {
    print_info "JSH ERP Docker 构建和部署脚本启动"
    
    # 检查参数
    case "${1:-}" in
        "config")
            show_config
            exit 0
            ;;
        "check")
            check_dependencies
            check_project_structure
            exit 0
            ;;
        "build")
            show_config
            check_dependencies
            check_project_structure
            build_backend
            build_frontend
            print_success "所有镜像构建完成！"
            exit 0
            ;;
        "push")
            print_info "推送镜像到仓库..."
            push_images
            exit 0
            ;;
        "deploy-config")
            generate_deploy_config
            show_deploy_instructions
            exit 0
            ;;
        "cleanup")
            cleanup
            exit 0
            ;;
        "all"|"")
            # 完整流程
            show_config
            check_dependencies
            check_project_structure
            build_backend
            build_frontend
            
            # 询问是否推送
            read -p "是否要推送镜像到仓库？(y/N): " -n 1 -r
            echo
            if [[ $REPLY =~ ^[Yy]$ ]]; then
                push_images
            fi
            
            # 生成部署配置
            generate_deploy_config
            show_deploy_instructions
            
            print_success "构建流程完成！"
            ;;
        *)
            print_info "用法: $0 [选项]"
            print_info ""
            print_info "选项:"
            print_info "  config        显示构建配置"
            print_info "  check         检查构建环境"
            print_info "  build         仅构建镜像"
            print_info "  push          仅推送镜像"
            print_info "  deploy-config 生成部署配置"
            print_info "  cleanup       清理构建缓存"
            print_info "  all           完整构建流程（默认）"
            print_info ""
            print_info "示例:"
            print_info "  $0            # 完整构建流程"
            print_info "  $0 build      # 仅构建镜像"
            print_info "  $0 push       # 推送已构建的镜像"
            exit 1
            ;;
    esac
}

# 信号处理
trap 'print_error "脚本被中断"; exit 1' INT TERM

# 执行主函数
main "$@" 