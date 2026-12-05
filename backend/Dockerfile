FROM node:22-alpine
WORKDIR /app
ENV NODE_ENV=production
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY --chown=node:node src ./src
# files may arrive with restrictive modes from the host; make sure the runtime user can read them
RUN chmod -R a+rX /app/src
USER node
EXPOSE 4000
CMD ["node", "src/index.js"]
