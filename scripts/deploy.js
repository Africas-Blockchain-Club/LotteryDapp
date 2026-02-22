const { ethers, upgrades } = require("hardhat");
require("dotenv").config();

async function main() {
    console.log("Deploying LotteryUpgradeable...");

    const Lottery = await ethers.getContractFactory("LotteryUpgradeable");

    const lottery = await upgrades.deployProxy(
        Lottery,
        [
            process.env.VRF_COORDINATOR,
            BigInt(process.env.VRF_SUBSCRIPTION_ID), // uint64
            process.env.KEY_HASH,
            parseInt(process.env.CALLBACK_GAS_LIMIT)  // uint32
        ],
        { initializer: "initialize" }
    );

    await lottery.waitForDeployment();

    console.log("🚀 Lottery deployed to:", await lottery.getAddress());
}

main().catch((error) => {
    console.error(error);
    process.exit(1);
});
