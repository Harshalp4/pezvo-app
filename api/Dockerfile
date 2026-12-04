# Pezvo API: build context is this api/ folder (Railway: `railway up` from api/).
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src
COPY Pezvo.API.csproj ./
RUN dotnet restore Pezvo.API.csproj
COPY . .
RUN dotnet publish Pezvo.API.csproj -c Release -o /app/publish /p:UseAppHost=false

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS final
WORKDIR /app
COPY --from=build /app/publish .
# Railway passes PORT; default 8080 elsewhere.
ENV ASPNETCORE_ENVIRONMENT=Production
CMD ["sh", "-c", "ASPNETCORE_URLS=http://+:${PORT:-8080} exec dotnet Pezvo.API.dll"]
