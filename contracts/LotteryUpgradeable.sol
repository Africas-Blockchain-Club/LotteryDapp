// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@chainlink/contracts/src/v0.8/vrf/interfaces/VRFCoordinatorV2Interface.sol";
import "@chainlink/contracts/src/v0.8/automation/interfaces/AutomationCompatibleInterface.sol";

contract LotteryUpgradeable is Initializable, UUPSUpgradeable, OwnableUpgradeable, ReentrancyGuardUpgradeable, AutomationCompatibleInterface {

    // --- Lottery Settings ---
    uint8 public constant BALL_COUNT = 7;
    uint8 public constant MIN_NUMBER = 1;
    uint8 public constant MAX_NUMBER = 49;
    
    uint64 public subscriptionId;
    bytes32 public keyHash;
    uint32 public callbackGasLimit;
    uint256 public pool;

    address public vrfCoordinator;
    VRFCoordinatorV2Interface private COORDINATOR;

    uint256 public currentRound;
    uint256 public roundEndTime;
    uint256 public roundDuration;

    mapping(uint256 => mapping(address => uint8[7])) public tickets; // round => player => ticket
    mapping(uint256 => uint8[7]) public winningNumbers;              // round => winning numbers
    mapping(uint256 => address[]) public roundPlayers;               // round => list of players
    mapping(uint256 => mapping(address => bool)) public hasBought;   // track if player bought ticket in round
    
    bool public automationEnabled;

    // --- Events ---
    event TicketBought(address player, uint8[7] numbers);
    event RoundDrawn(uint256 round, uint8[7] winningNumbers);
    event Payout(address player, uint256 amount);
    event RoundEnded(uint256 round);
    event AutomationTriggered(uint256 round);

    // --- Initializer ---
    function initialize(
        address _vrfCoordinator,
        uint64 _subscriptionId,
        bytes32 _keyHash,
        uint32 _callbackGasLimit
    ) public initializer {
        __Ownable_init(msg.sender);
        __UUPSUpgradeable_init();
        __ReentrancyGuard_init();

        vrfCoordinator = _vrfCoordinator;
        COORDINATOR = VRFCoordinatorV2Interface(_vrfCoordinator);

        subscriptionId = _subscriptionId;
        keyHash = _keyHash;
        callbackGasLimit = _callbackGasLimit;

        currentRound = 1;
        roundDuration = 5 minutes;
        automationEnabled = true;
        roundEndTime = block.timestamp + roundDuration;
    }

    // --- Buy a Ticket ---
    function buyTicket(uint8[7] calldata numbers) external payable nonReentrant {
        require(block.timestamp < roundEndTime, "Round ended");
        require(msg.value > 0, "Ticket requires ETH"); 
        require(!hasBought[currentRound][msg.sender], "Already bought");

        // Remove duplicates & validate numbers
        for (uint8 i = 0; i < BALL_COUNT; i++) {
            require(numbers[i] >= MIN_NUMBER && numbers[i] <= MAX_NUMBER, "Invalid number");
            for (uint8 j = 0; j < i; j++) {
                require(numbers[i] != numbers[j], "Duplicate numbers not allowed");
            }
        }

        // Track player if first ticket
        if (!hasBought[currentRound][msg.sender]) {
            roundPlayers[currentRound].push(msg.sender);
            hasBought[currentRound][msg.sender] = true;
        }

        tickets[currentRound][msg.sender] = numbers;
        pool += msg.value;

        emit TicketBought(msg.sender, numbers);
    }

    function checkUpkeep(bytes calldata) external view override returns (bool upkeepNeeded, bytes memory performData) {
        upkeepNeeded = automationEnabled && block.timestamp >= roundEndTime;
        performData = abi.encode(currentRound);
    }

    function performUpkeep(bytes calldata performData) external override {
        require(automationEnabled && block.timestamp >= roundEndTime, "Upkeep not needed");
        
        uint256 round = abi.decode(performData, (uint256));
        require(round == currentRound, "Invalid round");

        address[] memory players = roundPlayers[currentRound];
        
        if (players.length > 0) {
            _processPayout(players);
        }
        
        currentRound++;
        roundEndTime = block.timestamp + roundDuration;
        
        emit RoundEnded(round);
        emit AutomationTriggered(round);
    }

    function requestRandomNumbers() external onlyOwner {
        require(block.timestamp >= roundEndTime, "Round not ended yet");

        COORDINATOR.requestRandomWords(
            keyHash,
            subscriptionId,
            3,                
            callbackGasLimit,
            BALL_COUNT         
        );
    }

    function fulfillRandomWords(uint256, uint256[] memory randomWords) external {
        require(msg.sender == vrfCoordinator, "Only VRFCoordinator");

        uint8[7] memory results;

        for (uint8 i = 0; i < BALL_COUNT; i++) {
            uint8 number = uint8((randomWords[i] % MAX_NUMBER) + 1);
            
            // Prevent duplicates
            for (uint8 j = 0; j < i; j++) {
                if (results[j] == number) {
                    number = (number % MAX_NUMBER) + 1;
                    j = 0; // Recheck from start
                }
            }

            results[i] = number;
        }

        // Sort smallest to largest
        for (uint8 i = 0; i < BALL_COUNT - 1; i++) {
            for (uint8 j = i + 1; j < BALL_COUNT; j++) {
                if (results[i] > results[j]) {
                    (results[i], results[j]) = (results[j], results[i]);
                }
            }
        }

        winningNumbers[currentRound] = results;

        emit RoundDrawn(currentRound, results);
    }

    // --- Internal Payout Logic ---
    function _processPayout(address[] memory players) internal {
        uint256 remainingPool = pool;

        for (uint256 p = 0; p < players.length; p++) {
            uint8 matchCount = 0;
            uint8[7] memory ticket = tickets[currentRound][players[p]];
            uint8[7] memory winning = winningNumbers[currentRound];

            for (uint8 i = 0; i < BALL_COUNT; i++) {
                if (ticket[i] == winning[i]) matchCount++;
            }

            uint256 amount = 0;
            if (matchCount == 2) amount = (pool * 5) / 100;
            else if (matchCount == 3) amount = (pool * 10) / 100;
            else if (matchCount == 4) amount = (pool * 15) / 100;
            else if (matchCount == 5) amount = (pool * 20) / 100;
            else if (matchCount == 6) amount = (pool * 20) / 100;
            else if (matchCount == 7) amount = (pool * 30) / 100;

            if (amount > 0 && amount <= remainingPool) {
                remainingPool -= amount;
                (bool success, ) = payable(players[p]).call{value: amount}("");
                require(success, "Transfer failed");
                emit Payout(players[p], amount);
            }
        }

        // Owner takes 10% of remaining pool
        uint256 ownerFee = (remainingPool * 10) / 100;
        if (ownerFee > 0) {
            (bool success, ) = payable(owner()).call{value: ownerFee}("");
            require(success, "Owner fee transfer failed");
        }
        
        pool = remainingPool - ownerFee;  // Carries over to next round ✅
    }

    // --- Manual Payout (for admin override) ---
    function payout(address[] calldata players) external onlyOwner {
        require(block.timestamp >= roundEndTime, "Round not ended yet");
        _processPayout(players);
        currentRound++;
        roundEndTime = block.timestamp + roundDuration;
    }

    // --- Admin Functions ---
    function setAutomationEnabled(bool enabled) external onlyOwner {
        automationEnabled = enabled;
    }

    function setRoundDuration(uint256 duration) external onlyOwner {
        require(duration > 0, "Duration must be positive");
        roundDuration = duration;
    }

    function getRoundPlayers(uint256 round) external view returns (address[] memory) {
        return roundPlayers[round];
    }

    // --- UUPS Upgrade Authorization ---
    function _authorizeUpgrade(address) internal override onlyOwner {}
}
