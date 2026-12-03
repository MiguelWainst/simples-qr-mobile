FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY app.py .
ENV PHOTO_HOST=0.0.0.0 PYTHONDONTWRITEBYTECODE=1
EXPOSE 8081
USER 10001:10001
CMD ["python", "app.py"]
