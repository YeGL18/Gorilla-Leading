import {readFileSync} from 'node:fs';

// One word mask inherits the same web font, weight and tracking as the HTML wordmark.
export const wordmarkMarkup=readFileSync(new URL('./assets/gorilla-wordmark-v15.svg',import.meta.url),'utf8').trim();
