// Debug version - print intermediate values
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
    arr.forEach(t => {
        if (t.length !== 16) {
            console.error(`Component length ${t.length} != 16`);
        }
    });
    let e = xor(arr[0], arr[1]);
    for (let i = 2; i < arr.length; i++) {
        e = xor(e, arr[i]);
    }
    return Buffer.from(e);
}

function getKey(materialDir) {
    const fdData = readFd(materialDir);
    console.log('fd components:', fdData.map(d => Array.from(d)));
    
    const salt = readDirBytes(path.resolve(materialDir, 'ac'));
    console.log('salt:', Array.from(salt), 'length:', salt.length);
    
    // Replicate: t.concat(this.component) -> [fd0, fd1, fd2, component]
    const allComponents = [...fdData, component];
    console.log('num components:', allComponents.length);
    
    const xorResult = xorComponents(allComponents);
    console.log('xorResult:', Array.from(xorResult), 'length:', xorResult.length);
    
    // pbkdf2Sync(password, salt, iterations, keylen, digest)
    // Original: s.toString() where s is Buffer
    const passwordStr = xorResult.toString();
    console.log('passwordStr (hex):', Buffer.from(passwordStr).toString('hex'));
    
    const derived = crypto.pbkdf2Sync(passwordStr, Buffer.from(salt), 10000, 16, 'sha256');
    console.log('rootKey:', Array.from(new Int8Array(derived)));
    
    const workMaterial = readDirBytes(path.resolve(materialDir, 'ce'));
    console.log('workMaterial length:', workMaterial.length);
    
    // decrypt(rootKey, workMaterial)
    const data = workMaterial;
    const ivLen = ((255 & data[0]) << 24) | ((255 & data[1]) << 16) | ((255 & data[2]) << 8) | (255 & data[3]);
    console.log('ivLen:', ivLen);
    const ciphertextLen = data.length - 4 - ivLen;
    console.log('ciphertextLen:', ciphertextLen);
    const iv = data.slice(4, 4 + ivLen);
    const decipher = crypto.createDecipheriv('aes-128-gcm', derived, Buffer.from(iv));
    const authTag = data.slice(data.length - 16);
    decipher.setAuthTag(Buffer.from(authTag));
    try {
        const decrypted = decipher.update(data.subarray(4 + ivLen, data.length - 16));
        const final = decipher.final();
        const keyBytes = Buffer.concat([decrypted, final]);
        console.log('decrypted key length:', keyBytes.length);
        return new Int8Array(keyBytes);
    } catch(e) {
        console.error('Decrypt failed:', e.message);
        return null;
    }
}

function decryptPwd(materialDir, encryptedHex) {
    const key = getKey(materialDir);
    if (!key) return null;
    const data = new Int8Array(Buffer.from(encryptedHex, 'hex'));
    const ivLen = ((255 & data[0]) << 24) | ((255 & data[1]) << 16) | ((255 & data[2]) << 8) | (255 & data[3]);
    const ciphertextLen = data.length - 4 - ivLen;
    const iv = data.slice(4, 4 + ivLen);
    const decipher = crypto.createDecipheriv('aes-128-gcm', Buffer.from(key), Buffer.from(iv));
    const authTag = data.slice(data.length - 16);
    decipher.setAuthTag(Buffer.from(authTag));
    try {
        const decrypted = decipher.update(data.subarray(4 + ivLen, data.length - 16));
        const final = decipher.final();
        return Buffer.concat([decrypted, final]).toString('utf-8');
    } catch(e) {
        console.error('Password decrypt failed:', e.message);
        return null;
    }
}

const materialDir = 'E:/workspace/Certificate/material';
const storePwdEncrypted = '0000001A40D0BDF331B0B209F3E1DDA3A3ADCDC02CD89BE8EFDCA394EC007E24381243FE7AA8A5F7DFED';
const keyPwdEncrypted = '0000001A134E0F10ED9A9DA64BFAB96E5B7DE7579BD4ACA80293DFF69F825D06EB208DC7B29FA5C8F1E9';

console.log('=== Decrypting storePassword ===');
const storePwd = decryptPwd(materialDir, storePwdEncrypted);
console.log('storePassword:', storePwd);

console.log('\n=== Decrypting keyPassword ===');
const keyPwd = decryptPwd(materialDir, keyPwdEncrypted);
console.log('keyPassword:', keyPwd);
