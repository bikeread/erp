# 多阶段构建 - 构建阶段
FROM node:16-alpine AS builder

# 设置工作目录
WORKDIR /app

# 代理配置参数
ARG HTTP_PROXY
ARG HTTPS_PROXY  
ARG NO_PROXY

# 设置代理环境变量（如果提供）
ENV HTTP_PROXY=${HTTP_PROXY}
ENV HTTPS_PROXY=${HTTPS_PROXY}
ENV NO_PROXY=${NO_PROXY}

# 设置npm镜像源（国内环境优化）
RUN npm config set registry https://registry.npmmirror.com/ && \
    npm config set disturl https://npmmirror.com/dist && \
    npm config set electron_mirror https://npmmirror.com/mirrors/electron/ && \
    npm config set sass_binary_site https://npmmirror.com/mirrors/node-sass/ && \
    npm config set phantomjs_cdnurl https://npmmirror.com/mirrors/phantomjs/ && \
    npm cache clean --force

# 复制package文件，利用Docker缓存
COPY package*.json ./

# 安装依赖（使用legacy-peer-deps解决版本冲突）
RUN npm install --legacy-peer-deps --no-optional

# 复制源代码
COPY . .

# 构建应用
RUN npm run build

# 运行阶段 - Nginx服务
FROM nginx:alpine

# 安装必要的工具
RUN apk add --no-cache curl tzdata

# 设置时区
ENV TZ=Asia/Shanghai
RUN ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && echo $TZ > /etc/timezone

# 从构建阶段复制构建产物
COPY --from=builder /app/dist /usr/share/nginx/html

# 复制nginx配置文件
COPY docker/frontend/default.conf /etc/nginx/conf.d/default.conf

# 创建日志目录并设置权限
RUN mkdir -p /var/log/nginx && \
    chown -R nginx:nginx /var/log/nginx && \
    chown -R nginx:nginx /usr/share/nginx/html

# 暴露端口
EXPOSE 80

# 健康检查
HEALTHCHECK --interval=30s --timeout=10s --retries=3 \
  CMD curl -f http://localhost/health || exit 1

# 启动Nginx（前台运行）
CMD ["nginx", "-g", "daemon off;"] 