FROM python:3.12-slim

WORKDIR /app

# CPU-only PyTorch: the default build includes CUDA and is several GB larger.
RUN pip install --no-cache-dir torch --index-url https://download.pytorch.org/whl/cpu

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

# Download the embedding model at build time, so pods start without internet access.
RUN python -c "from sentence_transformers import SentenceTransformer; SentenceTransformer('all-MiniLM-L6-v2')"
ENV HF_HUB_OFFLINE=1
# Print logs immediately; without a terminal Python buffers its output.
ENV PYTHONUNBUFFERED=1

COPY . .

CMD ["python", "main.py"]
