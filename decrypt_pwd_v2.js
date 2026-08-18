// Fixed: use latin1/binary encoding for password string
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const component = new Int8Array([49,243,9,115,214,175,91,184,211,190,177,88,101,131,192,119]);

function readDirBytes(dirPath) {
    const files = fs.readdirSync(dirPath).filter(f => f !== '.DS_Store');
    const data = fs.readFileSync(path.resolve(dirPath, files[0]));
    return new Int8Array(data);
}

function readFd(materialDir) {
    const fdPath = path.resolve(materialDir, 'fd');
    const entries = fs.readdirSync(fdPath).filter(f => f !== '.DS_Store');
    const result = [];
    entries.forEach(e => {
        result.push(readDirBytes(path.resolve(fdPath, e)));
    });
    return result;
}

function xor(a, b) {
    const result = new Int8Array(a.byteLength);
    for (let i = 0; i < a.byteLength; i++) {
        result[i] = a[i] ^ b[i];
    }
    return result;
}

function xorComponents(arr) {
    let e = xor(arr[0], arr[1]);
    for (let i = 2; i < arr.length; i++) {
        e = xor(e, arr[i]);
    }
    return Buffer.from(e);
}

function getKey(materialDir) {
    const fdData = readFd(materialDir);
    const salt = readDirBytes(path.resolve(materialDir, 'ac'));
    
    const allComponents = [...fdData, component];
    const xorResult = xorComponents(allComponents);
    
    // The original code: s.toString() where s is Buffer.from(Int8Array)
    // In the original minified code, Buffer.from(e) converts Int8Array to Buffer
    // preserving raw bytes. Then .toString('utf-8') would mangle high bytes.
    // But maybe the original Node.js in DevEco handles this differently.
    // Let's try: pass the raw buffer directly as the password to pbkdf2Sync
    // Node.js pbkdf2Sync accepts Buffer as password
    
    const derived = crypto.pbkdf2Sync(xorResult, Buffer.from(salt), 10000, 16, 'sha256');
    
    const workMaterial = readDirBytes(path.resolve(materialDir, 'ce'));
    const data = workMaterial;
    const ivLen = ((255 & data[0]) << 24) | ((255 & data[1]) << 16) | ((255 & data[2]) << 8) | (255 & data[3]);
    const iv = data.slice(4, 4 + ivLen);
    const decipher = crypto.createDecipheriv('aes-128-gcm', derived, Buffer.from(iv));
    const authTag = data.slice(data.length - 16);
    decipher.setAuthTag(Buffer.from(authTag));
    try {
        const decrypted = decipher.update(data.subarray(4 + ivLen, data.length - 16));
        const final = decipher.final();
        return new Int8Array(Buffer.concat([decrypted, final]));
    } catch(e) {
        // Try with .toString('latin1')
        const derived2 = crypto.pbkdf2Sync(xorResult.toString('latin1'), Buffer.from(salt), 10000, 16, 'sha256');
        const decipher2 = crypto.createDecipheriv('aes-128-gcm', derived2, Buffer.from(iv));
        decipher2.setAuthTag(Buffer.from(authTag));
        try {
            const d2 = decipher2.update(data.subarray(4 + ivLen, data.length - 16));
            const f2 = decipher2.final();
            return new Int8Array(Buffer.concat([d2, f2]));
        } catch(e2) {
            console.error('Both attempts failed:', e.message, '/', e2.message);
            return null;
        }
    }
}

function decryptPwd(materialDir, encryptedHex) {
    const key = getKey(materialDir);
    if (!key) return null;
    const data = new Int8Array(Buffer.from(encryptedHex, 'hex'));
    const ivLen = ((255 & data[0]) << 24) | ((255 & data[1]) << 16) | ((255 & data[2]) << 8) | (255 & data[3]);
    const iv = data.slice(4, 4 + ivLen);
    const decipher = crypto.createDecipheriv('aes-128-gcm', Buffer.from(key), Buffer.from(iv));
    const authTag = data.slice(data.length - 16);
    decipher.setAuthTag(Buffer.from(authTag));
    const decrypted = decipher.update(data.subarray(4 + ivLen, data.length - 16));
    const final = decipher.final();
    return Buffer.concat([decrypted, final]).toString('utf-8');
}

const materialDir = 'E:/workspace/Certificate/material';
const storePwdEncrypted = '0000001A40D0BDF331B0B209F3E1DDA3A3ADCDC02CD89BE8EFDCA394EC007E24381243FE7AA8A5F7DFED';
const keyPwdEncrypted = '0000001A134E0F10ED9A9DA64BFAB96E5B7DE7579BD4ACA80293DFF69F825D06EB208DC7B29FA5C8F1E9';

console.log('storePassword:', decryptPwd(materialDir, storePwdEncrypted));
console.log('keyPassword:', decryptPwd(materialDir, keyPwdEncrypted));
