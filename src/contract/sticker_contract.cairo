use starknet::ContractAddress;
use starknet::storage::*;


#[derive(Drop, Serde, Clone, starknet::Store)]
pub struct StickerMetadata {
    pub name: ByteArray,
    pub description: ByteArray,
    pub tags: ByteArray, 
    pub category: ByteArray,
    pub creator_address: ContractAddress,
    pub creation_timestamp: u64,
    pub content_hash: ByteArray, 
}


#[starknet::interface]
pub trait IStickerContract<TContractState> {
    fn create_sticker(
        ref self: TContractState,
        name: ByteArray,
        description: ByteArray,
        tags: ByteArray,
        category: ByteArray,
        content_hash: ByteArray,
        initial_supply: u256 
    ) -> u256;

    fn get_sticker_metadata(self: @TContractState, sticker_id: u256) -> StickerMetadata;
    fn get_stickers_by_creator(self: @TContractState, creator_address: ContractAddress) -> Array<u256>;
    fn get_total_sticker_count(self: @TContractState) -> u256;
    fn get_sticker_creation_timestamp(self: @TContractState, sticker_id: u256) -> u64;
}


#[starknet::contract]
pub mod StickerContract {
    
    use openzeppelin::token::erc1155::ERC1155Component;
    use openzeppelin::token::erc1155::ERC1155HooksEmptyImpl;
    use openzeppelin::introspection::src5::SRC5Component;
    use openzeppelin::access::ownable::OwnableComponent;
    use starknet::ContractAddress;
    use starknet::get_caller_address;
    use starknet::get_block_timestamp;
    use starknet::storage::{
        Map,
        StorageMapReadAccess,
        StorageMapWriteAccess,
        StoragePointerReadAccess,
        StoragePointerWriteAccess,
    };
    use core::array::ArrayTrait;
    use core::traits::Into;
    use super::StickerMetadata; 

   
    component!(path: ERC1155Component, storage: erc1155Storage, event: ERC1155Event);
    component!(path: SRC5Component, storage: src5Storage, event: SRC5Event);
    component!(path: OwnableComponent, storage: ownableStorage, event: OwnableEvent);


    #[abi(embed_v0)]
    impl ERC1155Impl = ERC1155Component::ERC1155Impl<ContractState>;

    #[abi(embed_v0)]
    impl ERC1155MetadataURIImpl = ERC1155Component::ERC1155MetadataURIImpl<ContractState>;

    #[abi(embed_v0)]
    impl ERC1155Camel = ERC1155Component::ERC1155CamelImpl<ContractState>;
    impl ERC1155InternalImpl = ERC1155Component::InternalImpl<ContractState>;

    #[abi(embed_v0)]
    impl SRC5Impl = SRC5Component::SRC5Impl<ContractState>;

    #[abi(embed_v0)]
    impl OwnableMixinImpl = OwnableComponent::OwnableMixinImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;


    #[storage]
    pub struct Storage {
        #[substorage(v0)]
        erc1155Storage: ERC1155Component::Storage,
        #[substorage(v0)]
        src5Storage: SRC5Component::Storage,
        #[substorage(v0)]
        ownableStorage: OwnableComponent::Storage,

        stickers: Map<u256, StickerMetadata>,
        next_sticker_id: u256,
        total_sticker_count: u256,
        creator_sticker_count: Map<ContractAddress, u64>,
        creator_sticker_ids: Map<(ContractAddress, u64), u256>, 
        max_name_len: u32,
        max_description_len: u32,
        max_tags_len: u32,
        max_category_len: u32,
        max_content_hash_len: u32,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        #[flat]
        ERC1155Event: ERC1155Component::Event,
        #[flat]
        SRC5Event: SRC5Component::Event,
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        StickerCreated: StickerCreated,
    }

    #[derive(Drop, Serde, starknet::Event)]
    pub struct StickerCreated {
        sticker_id: u256,
        creator: ContractAddress,
        name: ByteArray,
        category: ByteArray,
        content_hash: ByteArray,
        timestamp: u64,
        initial_supply: u256,
    }

    #[constructor]
    fn constructor(
        ref self: ContractState, 
        token_uri: ByteArray,
        recipient: ContractAddress,
        token_ids: Span<u256>,
        values: Span<u256>,
        owner: ContractAddress

    ) {
        self.erc1155Storage.initializer(token_uri);
        self.erc1155Storage.batch_mint_with_acceptance_check(recipient, token_ids, values, array![].span());
        self.ownableStorage.initializer(owner);
        self.next_sticker_id.write(0);
        self.total_sticker_count.write(0);
        self.max_name_len.write(8); 
        self.max_description_len.write(32); 
        self.max_tags_len.write(16); 
        self.max_category_len.write(4); 
        self.max_content_hash_len.write(16); 
    }


    fn owner(self: @ContractState) -> ContractAddress {
        self.ownableStorage.owner()
    }

    fn transfer_ownership(ref self: ContractState, new_owner: ContractAddress) {
        self.ownableStorage.transfer_ownership(new_owner)
    }

    fn renounce_ownership(ref self: ContractState) {
        self.ownableStorage.renounce_ownership()
    }

    fn balance_of(self: @ContractState, account: ContractAddress, id: u256) -> u256 {
        self.erc1155Storage.balance_of(account, id)
    }

    fn balance_of_batch(
        self: @ContractState,
        accounts: Span<ContractAddress>,
        ids: Span<u256>
    ) -> Span<u256> {
        self.erc1155Storage.balance_of_batch(accounts, ids)
    }

    fn is_approved_for_all(
        self: @ContractState,
        account: ContractAddress,
        operator: ContractAddress
    ) -> bool {
        self.erc1155Storage.is_approved_for_all(account, operator)
    }

    fn set_approval_for_all(
        ref self: ContractState,
        operator: ContractAddress,
        approved: bool
    ) {
        self.erc1155Storage.set_approval_for_all(operator, approved)
    }

    fn safe_transfer_from(
        ref self: ContractState,
        from: ContractAddress,
        to: ContractAddress,
        id: u256,
        amount: u256,
        data: Span<felt252>
    ) {
        self.erc1155Storage.safe_transfer_from(from, to, id, amount, data)
    }

    fn safe_batch_transfer_from(
        ref self: ContractState,
        from: ContractAddress,
        to: ContractAddress,
        ids: Span<u256>,
        amounts: Span<u256>,
        data: Span<felt252>
    ) {
        self.erc1155Storage.safe_batch_transfer_from(from, to, ids, amounts, data)
    }


    #[abi(embed_v0)]
    pub impl StickerContractImpl of super::IStickerContract<ContractState> {
       
        fn create_sticker(
            ref self: ContractState,
            name: ByteArray,
            description: ByteArray,
            tags: ByteArray,
            category: ByteArray,
            content_hash: ByteArray,
            initial_supply: u256
        ) -> u256 {
            let caller = get_caller_address();
            let timestamp = get_block_timestamp();

            // Validate metadata (string length limits and non-empty checks)
            self._validate_metadata(name.clone(), description.clone(), tags.clone(), category.clone(), content_hash.clone());
            assert(initial_supply > 0, 'Initial supply must be > 0');

            let current_id = self.next_sticker_id.read();
            let new_sticker_id = current_id + 1;

            let new_metadata = StickerMetadata {
                name,
                description,
                tags,
                category,
                creator_address: caller,
                creation_timestamp: timestamp,
                content_hash,
            };


            self.stickers.write(new_sticker_id, new_metadata.clone());

            let creator_idx = self.creator_sticker_count.read(caller);
            self.creator_sticker_ids.write((caller, creator_idx), new_sticker_id);
            self.creator_sticker_count.write(caller, creator_idx + 1);

            self.next_sticker_id.write(new_sticker_id); 
            self.total_sticker_count.write(self.total_sticker_count.read() + 1);

            self.erc1155Storage.mint_with_acceptance_check(caller, new_sticker_id, initial_supply, array![].span());

            self.emit(
                Event::StickerCreated(
                    StickerCreated {
                        sticker_id: new_sticker_id,
                        creator: caller,
                        name: new_metadata.name.clone(),
                        category: new_metadata.category,
                        content_hash: new_metadata.content_hash,
                        timestamp: new_metadata.creation_timestamp,
                        initial_supply,
                    }
                )
            );

            new_sticker_id
        }

        
        fn get_sticker_metadata(self: @ContractState, sticker_id: u256) -> StickerMetadata {
            self.stickers.read(sticker_id)
        }

    
        fn get_stickers_by_creator(self: @ContractState, creator_address: ContractAddress) -> Array<u256> {
            let mut result = array![];
            let count = self.creator_sticker_count.read(creator_address);
            
            // Create a range iterator and collect sticker IDs
            let mut iter = (0..count).into_iter();
            
            loop {
                match iter.next() {
                    Option::Some(i) => {
                        let sticker_id = self.creator_sticker_ids.read((creator_address, i));
                        result.append(sticker_id);
                    },
                    Option::None => {
                        break;
                    },
                };
            };
            result
        }

        fn get_total_sticker_count(self: @ContractState) -> u256 {
            self.total_sticker_count.read()
        }

       
        fn get_sticker_creation_timestamp(self: @ContractState, sticker_id: u256) -> u64 {
            self.stickers.read(sticker_id).creation_timestamp
        }
    }

    #[generate_trait]
    impl InternalImpl of InternalTrait {
        
        fn _validate_metadata(
            self: @ContractState,
            name: ByteArray,
            description: ByteArray,
            tags: ByteArray,
            category: ByteArray,
            content_hash: ByteArray
        ) {
            assert!(name.len() > 0, "StickerContract: Name cannot be empty");
            assert!(name.len() <= self.max_name_len.read(), "StickerContract: Name too long");
            assert!(description.len() > 0, "StickerContract: Description cannot be empty");
            assert!(description.len() <= self.max_description_len.read(), "StickerContract: Description too long");
            assert!(tags.len() <= self.max_tags_len.read(), "StickerContract: Tags too long");
            assert!(category.len() > 0, "StickerContract: Category cannot be empty");
            assert!(category.len() <= self.max_category_len.read(), "StickerContract: Category too long");
            assert!(content_hash.len() > 0, "StickerContract: Content hash cannot be empty");
            assert!(content_hash.len() <= self.max_content_hash_len.read(), "StickerContract: Content hash too long");
        }
    }
}