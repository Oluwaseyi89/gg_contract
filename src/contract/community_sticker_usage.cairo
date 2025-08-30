#[starknet::contract]
mod CommunityStickerUsage {
    use starknet::ContractAddress;
    use starknet::get_caller_address;
    use starknet::get_block_timestamp;
    use core::traits::Into;
    use core::integer::u256;
    use starknet::storage::{
        Map, 
        StoragePointerReadAccess, 
        StoragePointerWriteAccess,
        StorageMapReadAccess,
        StorageMapWriteAccess
    };

    use crate::contract::sticker_contract::IStickerContractDispatcher;
    use crate::contract::sticker_contract::IStickerContractDispatcherTrait;

    const ONE_DAY: u64 = 86400;

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        StickerUsed: StickerUsed,
        DailyLimitExceeded: DailyLimitExceeded,
        PaymentProcessed: PaymentProcessed,
        DailyUsageReset: DailyUsageReset,
    }

    #[derive(Drop, starknet::Event)]
    struct StickerUsed {
        user: ContractAddress,
        sticker_id: u256,
        timestamp: u64,
        was_free: bool,
    }

    #[derive(Drop, starknet::Event)]
    struct DailyLimitExceeded {
        user: ContractAddress,
        sticker_id: u256,
        cost: u128,
    }

    #[derive(Drop, starknet::Event)]
    struct PaymentProcessed {
        from: ContractAddress,
        to: ContractAddress,
        amount: u128,
        sticker_id: u256,
    }

    #[derive(Drop, starknet::Event)]
    struct DailyUsageReset {
        day_number: u64,
    }

    #[storage]
    struct Storage {
        admin: ContractAddress,
        core_sticker_contract: ContractAddress,
        daily_free_limit: u64,
        cost_per_excess_use: u128,
        treasury: ContractAddress,

        daily_usage: Map::<(ContractAddress, u64), u64>,
        last_reset_day: u64,
    }

    #[constructor]
    fn constructor(
        ref self: ContractState,
        core_contract: ContractAddress,
        admin: ContractAddress,
        treasury: ContractAddress
    ) {
        self.admin.write(admin);
        self.core_sticker_contract.write(core_contract);
        self.treasury.write(treasury);
        self.daily_free_limit.write(10);
        self.cost_per_excess_use.write(1000000000000000);
        self.last_reset_day.write(get_block_timestamp() / ONE_DAY);
    }

    #[external(v0)]
    fn use_sticker(ref self: ContractState, sticker_id: u256) {
        let user = get_caller_address();
        let current_time = get_block_timestamp();
        let day_number = current_time / ONE_DAY;

         if current_time - self.last_reset_day.read() >= 86400 {
            self.last_reset_day.write(current_time);
            self._maybe_reset_daily_counts(day_number); 
            self.emit(Event::DailyUsageReset( DailyUsageReset { day_number: day_number } ));
        }

        self._maybe_reset_daily_counts(day_number);

        let core_address = self.core_sticker_contract.read();
        let core_contract = IStickerContractDispatcher { contract_address: core_address };
        
        let _metadata = core_contract.get_sticker_metadata(sticker_id);

        let (usage_count, cost) = self._calculate_current_usage_and_cost(user, day_number);

        if cost > 0 {
            self._process_payment(user, sticker_id, cost);
        }

        self.daily_usage.write((user, day_number), usage_count + 1);

        self.emit(Event::StickerUsed(StickerUsed { 
            user, 
            sticker_id, 
            timestamp: current_time, 
            was_free: cost == 0 
        }));
    }

    #[external(v0)]
    fn get_daily_usage(self: @ContractState, user: ContractAddress) -> u64 {
        let current_time = get_block_timestamp();
        let day_number = current_time / ONE_DAY;
        self.daily_usage.read((user, day_number))
    }

    #[external(v0)]
    fn set_daily_limit(ref self: ContractState, new_limit: u64) {
        self._only_admin();
        self.daily_free_limit.write(new_limit);
    }

    #[external(v0)]
    fn set_excess_cost(ref self: ContractState, new_cost: u128) {
        self._only_admin();
        self.cost_per_excess_use.write(new_cost);
    }

    #[external(v0)]
    fn set_core_contract(ref self: ContractState, new_address: ContractAddress) {
        self._only_admin();
        self.core_sticker_contract.write(new_address);
    }

    #[external(v0)]
    fn set_treasury(ref self: ContractState, new_treasury: ContractAddress) {
        self._only_admin();
        self.treasury.write(new_treasury);
    }


    #[generate_trait]
    impl InternalImpl of InternalTrait {
        fn _maybe_reset_daily_counts(ref self: ContractState, current_day: u64) {
            let last_reset_day = self.last_reset_day.read();
            if current_day > last_reset_day {
                self.last_reset_day.write(current_day);
                self.emit(Event::DailyUsageReset(DailyUsageReset { day_number: current_day }));
            }
        }

        fn _calculate_current_usage_and_cost(
            self: @ContractState, user: ContractAddress, day_number: u64
        ) -> (u64, u128) {
            let usage_count = self.daily_usage.read((user, day_number));
            let free_limit = self.daily_free_limit.read();
            let cost_per_use = self.cost_per_excess_use.read();

            if usage_count < free_limit {
                (usage_count, 0)
            } else {
                (usage_count, cost_per_use)
            }
        }

        fn _process_payment(ref self: ContractState, from: ContractAddress, sticker_id: u256, amount: u128) {

            let core_address = self.core_sticker_contract.read();
            let core_contract = IStickerContractDispatcher { contract_address: core_address };
            let _metadata = core_contract.get_sticker_metadata(sticker_id);

            let treasury = self.treasury.read();

            let _sticker_owner = _metadata.creator_address;

            ///You can create process payment implementation for sticker  in future
            
            self.emit(Event::PaymentProcessed(PaymentProcessed { 
                from, 
                to: treasury, 
                amount, 
                sticker_id 
            }));
        }

        fn _only_admin(self: @ContractState) {
            let admin = self.admin.read();
            assert(get_caller_address() == admin, 'Caller is not admin');
        }
    }
}