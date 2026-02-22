const { spawn } = require('child_process');
const path = require('path');

const projectDir = '/home/preci/lottery-dapp';

async function runCommand(command, args, cwd) {
    return new Promise((resolve, reject) => {
        console.log(`\n📝 Running: ${command} ${args.join(' ')}`);
        console.log(`📂 Directory: ${cwd}\n`);
        
        const proc = spawn(command, args, { 
            cwd, 
            stdio: 'inherit',
            shell: true
        });

        proc.on('close', (code) => {
            if (code !== 0) {
                reject(new Error(`Command failed with exit code ${code}`));
            } else {
                resolve();
            }
        });
    });
}

async function main() {
    try {
        console.log('='.repeat(50));
        console.log('🔨 COMPILING CONTRACT');
        console.log('='.repeat(50));
        
        await runCommand('npx', ['hardhat', 'compile'], projectDir);

        console.log('\n' + '='.repeat(50));
        console.log('🚀 DEPLOYING TO SEPOLIA');
        console.log('='.repeat(50));
        
        await runCommand('npx', ['hardhat', 'run', 'scripts/deploy.js', '--network', 'sepolia'], projectDir);

        console.log('\n' + '='.repeat(50));
        console.log('✅ DEPLOYMENT COMPLETE!');
        console.log('='.repeat(50));
        console.log('\n📌 Next steps:');
        console.log('1. Copy the contract address from above');
        console.log('2. Update CONTRACT_ADDRESS in frontend/src/App.js');
        console.log('3. Refresh the frontend\n');

    } catch (error) {
        console.error('\n❌ Error:', error.message);
        process.exit(1);
    }
}

main();
