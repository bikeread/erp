#!/bin/bash
# JSH ERP Backend Startup Script
set -e

echo "==================================="
echo "JSH ERP Backend Starting..."
echo "Java Version: $(java -version 2>&1 | head -n 1)"
echo "Memory Info: $(free -h | grep Mem)"
echo "Disk Space: $(df -h /app | tail -n 1)"
echo "==================================="

# 健康检查函数
health_check() {
    echo "Performing health check..."
    for i in {1..30}; do
        if curl -f http://localhost:9999/jshERP-boot/actuator/health > /dev/null 2>&1; then
            echo "✅ Application is healthy!"
            return 0
        fi
        echo "⏳ Waiting for application to start... ($i/30)"
        sleep 10
    done
    echo "❌ Application failed to start within 5 minutes"
    return 1
}

# 优雅关闭处理
graceful_shutdown() {
    echo "🛑 Received shutdown signal, gracefully stopping application..."
    if [ ! -z "$APP_PID" ]; then
        kill -TERM "$APP_PID"
        wait "$APP_PID"
    fi
    echo "✅ Application stopped successfully"
    exit 0
}

# 注册信号处理
trap graceful_shutdown SIGTERM SIGINT

# 启动应用
echo "🚀 Starting JSH ERP Backend..."
java $JAVA_OPTS -jar app.jar &
APP_PID=$!

# 等待应用进程
wait $APP_PID 