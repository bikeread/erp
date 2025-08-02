# JSH ERP 系统部署操作手册

> 🚀 在现有 Dify 服务器上部署 ERP 系统的完整指南（支持HTTPS）

## 📋 服务器环境信息

- **操作系统**: Debian 12 (bookworm)
- **Docker**: 27.5.0
- **Docker Compose**: v2.32.4
- **部署目录**: `/app`
- **现有服务**: Dify AI (nginx:80/443, postgres:5432), v2ray, certbot
- **SSL支持**: ✅ 已有 certbot 环境

## 🎯 部署架构

```
erp.llszone.com:8443 (HTTPS) 
    ↓
ERP Nginx (8081/8443端口，SSL终端) 
    ↓
ERP前端容器 :8080 ← → ERP后端容器 :9999
                        ↓
            MySQL :3307 + Redis :6380
```

## 🔧 端口分配

| 服务 | 端口 | 说明 |
|------|------|------|
| ERP Nginx | 8081 (HTTP) | 重定向到HTTPS |
| ERP Nginx | 8443 (HTTPS) | 外部安全访问入口 |
| ERP 前端 | 8080 | 内部前端服务 |
| ERP 后端 | 9999 | API服务 |
| ERP MySQL | 3307 | 数据库 |
| ERP Redis | 6380 | 缓存 |

## 📁 镜像构建和部署

### 1. 本地构建镜像（在开发机器上执行）

**创建后端 Dockerfile：**
```dockerfile
# 在你的后端项目根目录创建 Dockerfile
FROM maven:3.8.4-openjdk-8 AS builder

WORKDIR /app
COPY pom.xml .
RUN mvn dependency:go-offline -B

COPY src ./src
RUN mvn clean package -DskipTests

FROM openjdk:8-jre-slim

RUN apt-get update && apt-get install -y curl && rm -rf /var/lib/apt/lists/*

WORKDIR /opt
COPY --from=builder /app/target/*.jar app.jar

EXPOSE 9999

HEALTHCHECK --interval=30s --timeout=10s --retries=3 \
  CMD curl -f http://localhost:9999/jshERP-boot/actuator/health || exit 1

CMD ["java", "-jar", "app.jar"]
```

**创建前端 Dockerfile：**
```dockerfile
# 在你的前端项目根目录创建 Dockerfile
FROM node:16-alpine AS builder

WORKDIR /app

# 设置npm镜像源
RUN npm config set registry https://registry.npmjs.org/

# 复制package文件
COPY package*.json ./

# 安装依赖
RUN npm install --legacy-peer-deps

# 复制源代码
COPY . .

# 构建应用
RUN npm run build

# 运行阶段
FROM nginx:alpine

# 安装curl用于健康检查
RUN apk add --no-cache curl

# 复制构建产物
COPY --from=builder /app/dist /usr/share/nginx/html

# 创建nginx配置
RUN echo 'server {
    listen 80;
    server_name localhost;
    
    location / {
        root /usr/share/nginx/html;
        index index.html index.htm;
        try_files $uri $uri/ /index.html;
    }
    
    location /jshERP-boot/ {
        proxy_pass http://backend:9999/jshERP-boot/;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}' > /etc/nginx/conf.d/default.conf

EXPOSE 80

HEALTHCHECK --interval=30s --timeout=10s --retries=3 \
  CMD curl -f http://localhost/ || exit 1

CMD ["nginx", "-g", "daemon off;"]
```

### 2. 本地构建和推送镜像

```bash
# 替换为你的镜像仓库地址
REGISTRY="your-registry.com"  # 或者使用 Docker Hub: docker.io/your-username
VERSION="v1.0.0"

# 构建后端镜像
cd /path/to/your/backend
docker build -t ${REGISTRY}/jsh-erp-backend:${VERSION} .
docker build -t ${REGISTRY}/jsh-erp-backend:latest .

# 构建前端镜像
cd /path/to/your/frontend  
docker build -t ${REGISTRY}/jsh-erp-frontend:${VERSION} .
docker build -t ${REGISTRY}/jsh-erp-frontend:latest .

# 推送镜像到仓库
docker push ${REGISTRY}/jsh-erp-backend:${VERSION}
docker push ${REGISTRY}/jsh-erp-backend:latest
docker push ${REGISTRY}/jsh-erp-frontend:${VERSION}
docker push ${REGISTRY}/jsh-erp-frontend:latest
```

### 3. 服务器部署步骤

#### 3.1 创建项目目录

```bash
cd /app
mkdir jsh-erp
cd jsh-erp
```

#### 3.2 创建 docker-compose.yml

```yaml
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
      - ./init.sql:/docker-entrypoint-initdb.d/init.sql:ro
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

  # 后端服务（使用你的镜像）
  backend:
    image: your-registry.com/jsh-erp-backend:latest  # 替换为你的镜像地址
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
      - backend_logs:/opt/logs
      - backend_upload:/opt/upload
    networks:
      - erp-network
    depends_on:
      - mysql
      - redis

  # 前端服务（使用你的镜像）
  frontend:
    image: your-registry.com/jsh-erp-frontend:latest  # 替换为你的镜像地址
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
      - "8443:8443"   # HTTPS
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
```

### 4. 创建 nginx.conf (支持HTTPS)

```nginx
events {
    worker_connections 1024;
}

http {
    # 基础配置
    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    
    # 日志格式
    log_format main '$remote_addr - $remote_user [$time_local] "$request" '
                    '$status $body_bytes_sent "$http_referer" '
                    '"$http_user_agent" "$http_x_forwarded_for"';

    # Gzip压缩
    gzip on;
    gzip_vary on;
    gzip_min_length 1024;
    gzip_comp_level 6;
    gzip_types
        text/plain
        text/css
        text/xml
        text/javascript
        application/json
        application/javascript
        application/xml+rss
        application/atom+xml
        image/svg+xml;

    upstream erp_frontend {
        server frontend:80;
    }
    
    upstream erp_backend {
        server backend:9999;
    }

    # HTTP服务器 - 重定向到HTTPS
    server {
        listen 8081;
        server_name erp.llszone.com;

        # Let's Encrypt 证书验证
        location /.well-known/acme-challenge/ {
            root /var/www/certbot;
        }

        # 重定向所有HTTP请求到HTTPS
        location / {
            return 301 https://$server_name:8443$request_uri;
        }
    }

    # HTTPS服务器
    server {
        listen 8443 ssl http2;
        server_name erp.llszone.com;

        # SSL证书配置 (使用包含多域名的证书)
        ssl_certificate /etc/letsencrypt/live/llszone.com/fullchain.pem;
        ssl_certificate_key /etc/letsencrypt/live/llszone.com/privkey.pem;
        
        # SSL安全配置
        ssl_protocols TLSv1.2 TLSv1.3;
        ssl_ciphers ECDHE-RSA-AES128-GCM-SHA256:ECDHE-RSA-AES256-GCM-SHA384:ECDHE-RSA-AES128-SHA256:ECDHE-RSA-AES256-SHA384;
        ssl_prefer_server_ciphers off;
        ssl_session_cache shared:SSL:10m;
        ssl_session_timeout 10m;

        # 安全头
        add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
        add_header X-Frame-Options "SAMEORIGIN" always;
        add_header X-Content-Type-Options "nosniff" always;
        add_header X-XSS-Protection "1; mode=block" always;
        add_header Referrer-Policy "no-referrer-when-downgrade" always;

        # 客户端上传大小限制
        client_max_body_size 50M;

        # 静态资源
        location ~* \.(js|css|png|jpg|jpeg|gif|ico|svg|woff|woff2|ttf|eot)$ {
            proxy_pass http://erp_frontend;
            expires 1y;
            add_header Cache-Control "public, immutable";
            add_header Vary Accept-Encoding;
        }

        # API代理
        location /jshERP-boot/ {
            proxy_pass http://erp_backend/jshERP-boot/;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            proxy_set_header X-Forwarded-Host $host;
            proxy_set_header X-Forwarded-Port $server_port;
            
            proxy_connect_timeout 60s;
            proxy_send_timeout 60s;
            proxy_read_timeout 60s;
            
            # 缓冲配置
            proxy_buffering on;
            proxy_buffer_size 4k;
            proxy_buffers 8 4k;
            proxy_busy_buffers_size 8k;
        }

        # 前端路由
        location / {
            proxy_pass http://erp_frontend;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            
            # SPA路由支持
            try_files $uri $uri/ @frontend;
        }

        location @frontend {
            proxy_pass http://erp_frontend;
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
        }

        # 健康检查
        location = /health {
            access_log off;
            return 200 "ERP System OK - HTTPS";
            add_header Content-Type text/plain;
        }

        # 错误页面
        error_page 500 502 503 504 /50x.html;
        location = /50x.html {
            return 500 "ERP System Error";
        }
    }
}
```

### 5. 创建数据库初始化文件 init.sql

```sql
-- 基础表结构（简化版，实际使用时替换为完整的jsh_erp.sql）
CREATE TABLE IF NOT EXISTS `user` (
  `id` bigint(20) NOT NULL AUTO_INCREMENT,
  `username` varchar(255) COLLATE utf8_bin DEFAULT NULL,
  `login_name` varchar(255) COLLATE utf8_bin DEFAULT NULL,
  `password` varchar(255) COLLATE utf8_bin DEFAULT NULL,
  PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8 COLLATE=utf8_bin;

-- 插入默认管理员账户 admin/123456
INSERT INTO `user` (`username`, `login_name`, `password`) VALUES 
('管理员', 'admin', 'e10adc3949ba59abbe56e057f20f883e');
```

### 6. 配置SSL证书

**为 erp.llszone.com 申请 SSL 证书：**

```bash
# 1. 停止占用80端口的服务（避免冲突）
docker stop docker-nginx-1

# 2. 申请包含ERP子域名的证书
docker run --rm -it \
  -v /app/dify/docker/volumes/certbot/conf:/etc/letsencrypt \
  -v /app/dify/docker/volumes/certbot/www:/var/www/certbot \
  -p 80:80 \
  certbot/certbot certonly --standalone \
  -d llszone.com \
  -d www.llszone.com \
  -d erp.llszone.com

# 3. 重新启动 Dify 的 nginx
docker start docker-nginx-1

# 4. 验证证书申请成功
openssl x509 -in /app/dify/docker/volumes/certbot/conf/live/llszone.com/fullchain.pem -text -noout | grep -A5 "Subject Alternative Name"
```

**⚠️ 重要提醒：**
- 申请证书前需要确保 `erp.llszone.com` 的 DNS 解析已指向服务器 IP
- 申请过程中会覆盖现有证书，请确认 Dify 服务使用相同的证书路径

### 7. 一键部署命令

```bash
# 确保在 /app/jsh-erp 目录下
cd /app/jsh-erp

# 如果使用私有镜像仓库，需要先登录
docker login your-registry.com

# 拉取最新镜像（可选，docker compose 会自动拉取）
docker pull your-registry.com/jsh-erp-backend:latest
docker pull your-registry.com/jsh-erp-frontend:latest

# 启动所有服务
docker compose up -d

# 查看服务状态
docker compose ps

# 查看日志
docker compose logs -f
```

**镜像更新部署：**
```bash
# 当你推送了新版本镜像后，在服务器上更新
docker compose pull  # 拉取最新镜像
docker compose up -d  # 重新创建使用新镜像的容器
```

## 🔍 验证部署

### 检查服务状态
```bash
docker compose ps
```

### 检查端口监听
```bash
ss -tuln | grep -E ":(3307|6380|8080|8081|8443|9999)"
```

### 访问系统
- **ERP系统 (HTTPS)**: https://erp.llszone.com:8443
- **HTTP重定向**: http://erp.llszone.com:8081 → https://erp.llszone.com:8443
- **API健康检查**: https://erp.llszone.com:8443/health
- **后端直连**: http://your-server-ip:9999/jshERP-boot/actuator/health

## 🛠️ 常用管理命令

### 服务管理
```bash
# 启动服务
docker compose up -d

# 停止服务
docker compose down

# 重启服务
docker compose restart

# 查看日志
docker compose logs -f [service_name]

# 进入容器
docker compose exec mysql mysql -u root -p
docker compose exec redis redis-cli -a redis_pass_2024
```

### SSL证书管理
```bash
# 查看证书信息
docker exec erp-nginx openssl x509 -in /etc/letsencrypt/live/llszone.com/fullchain.pem -text -noout

# 测试SSL配置
openssl s_client -connect erp.llszone.com:8443 -servername erp.llszone.com

# 续期证书（使用现有certbot）
docker run --rm -it \
  -v /app/dify/docker/volumes/certbot/conf:/etc/letsencrypt \
  -v /app/dify/docker/volumes/certbot/www:/var/www/certbot \
  certbot/certbot renew
```

### 数据备份
```bash
# 备份数据库
docker compose exec mysql mysqldump -u root -perp_root_2024 jsh_erp > backup_$(date +%Y%m%d).sql

# 备份上传文件
tar -czf uploads_backup_$(date +%Y%m%d).tar.gz -C /var/lib/docker/volumes/jsh-erp_backend_upload/_data .
```

## ⚠️ 注意事项

1. **端口冲突**: 确认端口 8081、8443 未被其他服务占用
2. **内存要求**: 建议至少 2GB 可用内存
3. **防火墙**: 需开放 8081(HTTP) 和 8443(HTTPS) 端口
4. **数据安全**: 生产环境请修改默认密码
5. **SSL证书**: 需要有效的域名和SSL证书
6. **域名解析**: 确保域名正确解析到服务器IP

## 🔧 故障排除

### 服务启动失败
```bash
# 查看详细错误
docker compose logs backend
docker compose logs mysql
docker compose logs nginx
```

### 端口被占用
```bash
# 查看进程
lsof -i :8081
lsof -i :8443
```

### SSL证书问题
```bash
# 检查证书文件
ls -la /app/dify/docker/volumes/certbot/conf/live/

# 测试nginx配置
docker exec erp-nginx nginx -t

# 查看SSL错误日志
docker compose logs nginx | grep -i ssl
```

### 数据库连接失败
```bash
# 测试数据库连接
docker compose exec mysql mysql -u erp_user -perp_pass_2024 -e "SELECT 1"
```

### HTTPS访问问题
```bash
# 检查SSL证书状态
curl -I https://erp.llszone.com:8443/health

# 测试HTTP重定向
curl -I http://erp.llszone.com:8081/
```

## 📞 系统信息

- **默认登录**: admin / 123456
- **HTTP访问**: http://erp.llszone.com:8081 (自动重定向)
- **HTTPS访问**: https://erp.llszone.com:8443
- **数据库**: MySQL 5.7 (端口3307)
- **缓存**: Redis 6 (端口6380)
- **架构**: Spring Boot + Vue.js
- **网络**: 独立Docker网络 (172.30.0.0/16)
- **SSL**: Let's Encrypt 证书支持

## 🔒 安全特性

- ✅ 强制HTTPS重定向
- ✅ 现代SSL协议 (TLS 1.2/1.3)
- ✅ 安全HTTP头配置
- ✅ 网络隔离 (独立Docker网络)
- ✅ 端口访问控制
- ✅ 文件上传大小限制 (50MB)

---

> 💡 **部署完成后记得修改默认密码并做好数据备份！**
> 🔒 **HTTPS访问地址**: https://erp.llszone.com:8443