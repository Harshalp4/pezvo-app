if (process.argv.includes('--if-vercel') && process.env.VERCEL !== '1' && process.env.VERCEL_PROJECT_ID !== 'prj_W7BjMlKN2dAeDHGsT0PJMQs2eR0e') process.exit(0);
console.error('Deployment blocked: this website is retired. Production belongs to https://github.com/Harshalp4/pezvo (main). Do not relink this folder or use --prebuilt.');
process.exit(1);
