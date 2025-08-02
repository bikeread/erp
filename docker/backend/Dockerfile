# 多阶段构建 - 构建阶段
FROM maven:3.8.5-openjdk-8 AS builder

# 设置维护者信息
LABEL maintainer="jsh-erp-team"
LABEL version="3.5.0"
LABEL description="JSH ERP Backend Build Stage"

# 设置工作目录
WORKDIR /app

# 设置Maven配置目录
RUN mkdir -p /root/.m2

# 复制宿主机的Maven settings.xml文件
# 请确保在构建上下文根目录下有settings.xml文件
COPY settings.xml /root/.m2/settings.xml

# 复制POM文件，利用Docker缓存机制
COPY pom.xml .

# 下载依赖（利用Docker缓存）
RUN mvn dependency:go-offline -B

# 复制源代码
COPY src ./src

# 构建应用
RUN mvn clean package -DskipTests -B -q

# 运行阶段 - 精简运行时镜像
FROM openjdk:8-jre-alpine

# 设置维护者信息
LABEL maintainer="jsh-erp-team"
LABEL version="3.5.0"
LABEL description="JSH ERP Backend Service"

# 安装必要的工具和中文字体支持
RUN apk add --no-cache \
    curl \
    wget \
    tzdata \
    ttf-dejavu \
    fontconfig \
    bash \
    && rm -rf /var/cache/apk/*

# 设置时区
ENV TZ=Asia/Shanghai
RUN ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && echo $TZ > /etc/timezone

# 创建应用用户（安全性考虑）
RUN addgroup -g 1000 jsh && \
    adduser -D -s /bin/bash -u 1000 -G jsh jsh

# 创建应用目录结构
RUN mkdir -p /app/logs \
             /opt/jshERP/upload \
             /opt/tmp/tomcat \
             /app/config && \
    chown -R jsh:jsh /app /opt/jshERP /opt/tmp

# 切换到应用用户
USER jsh

# 设置工作目录
WORKDIR /app

# 从构建阶段复制JAR文件
COPY --from=builder --chown=jsh:jsh /app/target/jshERP.jar ./app.jar

# 复制启动脚本
COPY --chown=jsh:jsh docker/backend/startup.sh /app/startup.sh
RUN chmod +x /app/startup.sh

# 设置JVM参数（生产环境优化）
ENV JAVA_OPTS="-Xms512m -Xmx2048m \
    -XX:+UseG1GC \
    -XX:MaxGCPauseMillis=200 \
    -XX:+UnlockExperimentalVMOptions \
    -XX:+UseCGroupMemoryLimitForHeap \
    -XX:+HeapDumpOnOutOfMemoryError \
    -XX:HeapDumpPath=/app/logs/ \
    -Dfile.encoding=UTF-8 \
    -Duser.timezone=Asia/Shanghai \
    -Djava.security.egd=file:/dev/./urandom \
    -Dspring.profiles.active=docker \
    -Dserver.port=9999 \
    -Dlogging.file.path=/app/logs \
    -Dmanagement.endpoints.web.exposure.include=health,info,metrics"

# 暴露端口
EXPOSE 9999

# 健康检查（启动后90秒开始检查）
HEALTHCHECK --interval=30s --timeout=10s --start-period=90s --retries=5 \
  CMD curl -f http://localhost:9999/jshERP-boot/actuator/health || exit 1

# 启动应用
ENTRYPOINT ["/app/startup.sh"] 