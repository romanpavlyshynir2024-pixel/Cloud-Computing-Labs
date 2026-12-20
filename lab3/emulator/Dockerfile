FROM python:3.12.12-slim-bookworm
RUN pip install --no-cache-dir httpx==0.28.1
COPY main.py /main.py
USER 10001
CMD ["python","/main.py"]
