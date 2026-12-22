const port = process.env.PORT || 3000;
const url = 'http://127.0.0.1:' + port + '/health';

async function checkHealth() {
  try {
    const response = await fetch(url);

    if (response.status === 200) {
      process.exit(0);
    } else {
      process.exit(1);
    }
  } catch (error) {
    console.error(error.message);
    process.exit(1);
  }
}

checkHealth();
