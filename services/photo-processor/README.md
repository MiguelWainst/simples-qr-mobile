# Microsserviço de fotos do Simples QR

O serviço roda na porta 8081. Ao salvar um produto com foto, o Flutter envia a imagem original e a sessão do proprietário para `POST /v1/photos`. O serviço valida a sessão no Supabase, corrige a orientação, limita o maior lado a 1.200 px e gera WebP. Depois armazena a imagem na pasta do proprietário no bucket `menu-photos` e devolve a URL.

O app usa a URL retornada ao salvar o produto. O log do serviço mostra dimensões e bytes de entrada e saída, e a API devolve os mesmos números. O maior lado da foto de entrada pode ser menor que 1.200 px. Nesse caso, o serviço não amplia a imagem.

## Demonstração em dois terminais

Requisitos para o serviço no Windows: Python 3.12 ou 3.13 e o bucket `menu-photos` inicializado pela [migração de fotos](../../supabase/migrations/002_menu_photos.sql). Use a mesma conta e o mesmo projeto Supabase que você já usa no aplicativo.

No primeiro PowerShell, na raiz do repositório, execute:

```powershell
python -m venv .venv
& .\.venv\Scripts\python.exe -m pip install -r services/photo-processor/requirements.txt
$env:SUPABASE_URL = 'https://homnbfuwrbidlomsnrdo.supabase.co'
$env:SUPABASE_ANON_KEY = 'sb_publishable_yHwqR3mpTN1EeRCPm4Jv4g_7RzAkbc_'
& .\.venv\Scripts\python.exe services/photo-processor/app.py
```

No segundo PowerShell, na raiz do repositório com o Flutter no PATH, execute:

```powershell
flutter run -d chrome --web-port 8080 --dart-define=PHOTO_SERVICE_URL=http://localhost:8081
```

1. Confirme que `http://localhost:8081/health` devolve `{"status":"ok"}`.
2. No app, abra **Área do proprietário → Produtos**, escolha uma foto grande e salve o produto.
3. Mostre o registro de redução no primeiro terminal e abra o cardápio publicado para ver a foto.

O endpoint aceita JPG, PNG ou WebP **estático**, até 12 MB e 24 megapixels. A chave configurada no serviço é a chave pública do projeto. As operações no Storage usam o token de sessão e as políticas de acesso do Supabase.

Para rodar em outro host, use HTTPS na URL fornecida ao Flutter e configure `PHOTO_ALLOWED_ORIGINS` com a origem do app web. O processo lê `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `PHOTO_HOST` (padrão `127.0.0.1`) e `PORT` (padrão `8081`). Sem `PHOTO_SERVICE_URL`, o Flutter faz o upload direto que já existia.

## Testes

Na pasta deste serviço, com as dependências instaladas, rode `python -m unittest -v`. A suíte simula o Supabase e comprova a compressão, o armazenamento, a validação da sessão e o retry do upload.

A imagem Docker pode ser construída da raiz com `docker build -t simples-qr-photo-processor services/photo-processor`.
