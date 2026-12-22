const api = require("void_api");
const answer: bigint = api.combine(8n, 2n);
console.log(answer.toString(), api.scale(2));
