# 贸易与订单 · Trade & Orders

## 中文手册

适用于 Dwarf Fortress 53.17 和 DFHack 53.17-r1。创意工坊包自带所需脚本；从源码安装时在仓库根目录运行以下命令，重启游戏并载入冒险存档。控制台的 `resident-contracts status` 会列出 `trade-orders`。与其他玩法合装时，在同一条安装命令中重复填写 `--plugin`。已有工匠订单仍保留原接单人、来料和交付进度。

```sh
python3 install.py --plugin trade-orders "/path/to/Dwarf Fortress"
```

| 在哪里 | 怎样操作 |
| --- | --- |
| 工坊、盔甲铺 | 靠近工匠，按 `k`，在原生对话谈订货、材料和工作条件。原店可沿已有贸易往来的商路查货、转订。可向接单人追问进展。按 `Q → 约定`，选中订单后按回车展开。可查看底价、交期和取货位置；工匠失联且来料尚可追回时，可在同一页确认退料。 |
| 发货地 | 按 `k` 找贸易负责人询问可承运的供货合同。对方会说清买家、用途、交期，以及有货的商铺、品类、品质、数量、单价和合价。答应时一次收到两笔钱：本地脚钱和整张货单的采买款。随后分别找店主易货买货。每名承运人在同一发货地最多有一张尚未报到的单。 |
| 途中 | 按 `Q` 查看运货笔记。按 `k` 对自有驮畜选择「交易」，可在同层横纵各 9 格内批量存取实物和选堆量，无需付款。选择「取出并放置在地上」（`Alt+P`）可将取出的货放在脚下。右键动物可牵引或松开，右键实际车辆可握住、松手或拴给挽畜。商队在路上运输，到目的地停留做买卖。 |
| 目的地 | 地图右侧的货单列出要带的物品和采买价值。进入约定收货区域，货单会显示「已到达交付点」，并指向实际卸货格。把实货放下，再向贸易官或约定店主报到。当地没有贸易站时，可约在有店主的商铺、摊位或市场树；知情店主经过收货点时可以代为盘点。即使全损，报到时仍按当地条件领取到付。 |
| 市场和杂货铺 | 按 `k` 对实际经营人选原版「交换、赠予、拿取或展示个人物品」，在个人易货中选择商品、钱币及数量。选「购买并放置在地上」（`Alt+P`）时，本次实际收到的货物放在脚下。杂货铺可从当地存货备出木手推车。愿意出售驮畜的畜主通过原生易货交割笼中的真实动物。商户要有相应牲畜、笼具或商品，钱袋和进货受当地资金限制。也可以完全自费买入普通商品、运往其他聚落出售。 |

**商路与当地习俗。** 通商取决于实际管辖据点的文明、双方外交和当时的局势。有人居住的哥布林暗堡在双方和平或中立、据点没有正在进行的征服或起事、交易对象也未与你为敌时可以通商。只要任一方的外交记录显示正在交战或发生武装冲突，该商路就会关闭。精灵树城同时尊重当地和商人所属文明的禁忌，检查原料、装饰和容器里的货。遇到忌伐木的商人，带有原生生长标记的木制品可以买卖；砍伐木和带禁忌装饰的物品会被拒绝。去树铺收货时，按笔记里的店名和方位找原树；卸货格可能在树冠的店主楼层。另一棵树或同一棵树的其他楼层不算到达。离开据点后，如果世界记录不能证明店主经过树铺，货物会等到下次有人实际经过再盘点。

原先已经签妥的运单保留原来的取货方式。新单的店内库存会随买卖变化；确认时若数量或价款改变，可以重新询价。有多张在途单时，点击右侧货单下方的下一张，或在货单上滚动切换。

**按单采买。** 负责人按每件商品的单价配好零钱。若本地文明没有铸过币，会使用与当地没有敌对关系的文明实际铸造的钱币。在指定店主的原生易货面板选货。若这些钱币列在物品栏，选足约定面值，再点「交易」或「购买并放置在地上」。已经买到的数量会从本单剩余的按约采买数量中扣除。

**向工匠订货。** 在原店同接单人谈妥材料、数量和底价；订购农作物种子时不再额外附带播种与收获季节提示。当地做好的货可以在原生易货里用货物、钱币或两者一起支付。异地调来的定制单按整批交割，选齐订单上的原物，再按约定总额付款。可在原生货币栏出钱，也可在物品栏选中订货地或店主文明铸造的币堆。退出易货仍可回来取货。

**工匠从哪里进货。** 本地能做的活可以直接向工匠订。例如织工需要能用的织机和一批合适的线，你也可以自己供线。缺货时在登记店主的原生订货对话问往来的商家。店主可调成品，也可给本店的工序订原料。沿途每段都要有实际交易记录或双方确认的供货约，还要有运力并允许这批货通行。报价会说出来源、中转地点、整批货价、脚钱和预计日期。公货按可支配数量留出。同行最近一周实际展示过的原件或能备齐原料的工序也可以报价。店主收到进料并付清供货人的钱才开工。封路时可以等，若有另一条可走的商路，可以回去听新报价再决定。旧运单继续按原约定取货。

**脚钱与信誉。** 运费的基础来自约定货单和行程。两地各自依据此前知道的承运信誉、负责人的性格和当地繁荣度定价。预付和到付各付一次。清点时核对品类、品质和数量，并评估实际新增货物的价值；同规格的替代品可以履约。职员要先知道有人报到，并经过相应收货点。能当场核实的高级官员可以结评。若全数遗失，可在原生对话直接说「这趟货全折在路上了」。若已有货物卸在收货点，职员仍会去清点；若确实没有交货，负责人当面照付、记下损失并派信使。收货地在待盘点期间暂缓向同一承运人发新单。全损结论要等信送到发货地后才能再向收货地接活。信使按商路传回结果，其他据点通过后续转述了解承运人。

**同一批货有几队来交。** 同一名职员在同一个收货点一并清点多队已报到的货时，按各队货单中尚缺的同类、合格品质数量分摊。比如两队分别应交 6 块和 3 块铁锭，只收到 3 块时，按 2 块和 1 块评价。多出来的货值由这批队伍平分，每件实物只入库一次。两地已经付出的脚钱照约保留。

**每天的供应与需求。** 冒险模式每天结一次公账。据点核对人口消耗、有原料和工位可开工的生产、实际工程与市场库存。眼下能用的存货和预计到期能收到的货分别计算。已经承诺或装船的货有各自的去向。可靠的来货可以减少重复订购，入库以后才能供当地使用。持续缺货可订一年、每季交一次的供货约。具体工程和采购走专项订单。商号按承诺、货源和路况安排队伍。你认领的量留给你，其余可以由其他队伍承运。商号也可以自行运货，到了市场再承担当时的价格。

**货和货款。** 贸易站的负责人出售公货与已经明确寄售的原物。用原生对话可请他代卖一批货，也可取回尚未售出的部分或领取实际售得的钱币。寄售货按报价用真币单独结清。供货合同的货款依实收规格计算，和给承运人的采买款及两头脚钱各记一笔。昂贵的布匹可以另入库，欠的粮食仍要补。当地人凭自己的经历或收到的消息谈商路。在酒馆和居民用 `k` 交谈时，有人确实听说了这笔生意，才会出现打听贸易的选项。

**离开后谁会买寄售货。** 居民按本人或所负责工坊的缺口、当地行情和可用钱款采购。商号会为已签合同进货，也会根据最近听到的目的地行情，扣除往返脚钱、运力限制和预计损耗后决定是否自行贩运。买方按寄售时约定的单价付款，一堆货可以分批卖。例如只卖出了十件中的三件，你可以回原贸易站领三件的钱，同时取回剩下七件。商号之后转卖的盈亏由商号承担。人在外地时，账上按原件保留每位买主的份额，能核实原物时才交割。原贸易站接任的经纪人也可以支付留给你的货款。

**快旅地图与已知地点。** 地图用白边紫色圆点标出当前可见的商队。时间推进时圆点跟随队伍，停驻时留在原处。在商队所在的路段结束快旅，可以见到领队和同行者，所运的实物随队同行。沿途可以交谈，到站后再买卖。接单后，右侧当前货单的交付地点在地图上用紫色方框标出。它在画面外时，紫色箭头指向所在方向。签下运单或工匠订单后，对方明确告知的据点会加入这位冒险者的地点知识，之后可在大地图寻找。

**跨模式。** 支持 Render 的 Living Realms **0.5.1**、**0.5.0** 和 **0.4.0**。新版桥接以 0.5.1 为主。启用其经济和物流后，同一时间线交接库存、资金、适用的供货合同和在途商队。合同带着本期实收、欠款和下一交期继续运行。堡垒专单、不能映射的商队或仍待核对的易货用各自的原账。重回目标要塞时，仍可识别的已收原货交给可接收的实际库存，原版盘点把它认作真实货物。没有可达且适用的库存格时，原货等待接收。退出时通过原生退隐保存到同一时间线，再重新接管该要塞。遇到存储格式或接棒冲突，可查看 DFHack 控制台。

没有 Living Realms 时，可以直接从冒险开始。首次进入独立冒险模式时，系统会在进入游戏前的 14 个矮人日准备期内预演并结算据点供需、供货合同与商队往来，使开局即有活跃商路与可接货单。独立版在冒险推进经济，切到要塞期间只接收实物。原交期照世界日历保留。回到冒险时，过期仍欠的货按迟交处理。新规则也适用于从旧档接的下一张货单。

## English handbook

The Workshop package includes its runtime. For a source installation, use the command above. Restart the game, load an Adventure Mode save and check `resident-contracts status` for `trade-orders`. Repeat `--plugin` in the same command for a combined installation. Existing artisan orders retain their original issuer, materials and progress.

| Place | What to do |
| --- | --- |
| Workshop or armor shop | Approach the craftsperson and use native `k` conversation to discuss goods, materials and terms. Ask the original shop for news. In the native journal, select the commission under Agreements and press Enter to read the terms or locate the shop. If the maker becomes unavailable and your material can still be recovered, confirm its return on the same page. |
| Point of departure | Use `k` to ask the local trade official about a load under a supply contract. The factor explains the buyer, the reason and the due date. The manifest lists actual merchandise by shop, goods, quality, quantity, unit price and line price. Signing pays both the local carriage fee and the shopping money up front. Buy the goods from the shopkeepers in native barter. A carrier can have one unreported contract per issuing settlement. |
| On the road | Consult your notes under `Q`. Use `k` and choose Trade with your own pack animal while it is on the same level and within nine tiles on each axis. Select goods and stack quantities on either side to move them without payment. Choose **Retrieve and place on the ground** (`Alt+P`) to unload the selected goods at your feet. Right-click animals to lead or release them and carts to handle the vehicle. Commercial caravans trade during their stop. |
| Destination | The manifest on the right lists the goods and their purchase values. On entering the receiving area it announces your arrival and points out the unloading tile. Drop the goods there and report to the trade official or named shopkeeper. Where there is no depot, the agreement may name a shop, stall or market tree. Its informed keeper can inspect the delivery on passing the receiving point. The destination pays its own fee when you report, including after a total loss. |
| Market or general store | Use `k` with the seller and choose the native option to exchange, give, take or show personal items. Choose **Purchase and place on the ground** (`Alt+P`) to set only the goods received in that sale at your feet. A general store with suitable supplies can offer a working wheelbarrow. An owner with a pack animal available for sale can trade the actual caged animal. Market stock and available cash limit what changes hands. You can also buy and sell ordinary merchandise on your own account. |

**Trade access and customs.** Trade follows the settlement’s current ruler, the relations between the parties and local conflicts. A populated goblin dark fortress can trade under peaceful or neutral relations if it is free of conquest or insurrection and the people involved are not hostile. If either side records skirmishing or total war, the route closes. In a forest retreat, the goods must respect both local customs and those of the merchant’s civilization. This includes decorations and nested cargo. A merchant who objects to felling trees accepts native grown wood and refuses felled wood or taboo decorations. For a tree shop, use the name and directions in your journal to find its own tree. The receiving tile can be on the shopkeeper’s level in the canopy. Both the tree and the level matter. After you leave, if the world has no record of the keeper passing that tree shop, the goods wait for a witnessed visit.

Older signed contracts keep their original pickup arrangements. The official checks shop quantities and prices again at confirmation. If terms change, ask for a fresh quote. With several contracts in transit, click the page link on the right-hand manifest or scroll over it to change contracts.

**Buying on a freight bill.** The official gives you change for each article. A settlement that has never minted coins uses actual coinage from a civilization on non-hostile terms. Select the listed goods in the named shopkeeper’s native barter sheet. If the shopping coins appear in the item list, select the agreed mint’s coins for the exact quoted amount, then choose Trade or **Purchase and place on the ground**. Completed purchases reduce the quantity covered by the bill.

**Ordering from a craftsperson.** Agree on materials, quantity and the minimum price with the supplier; crop seed orders omit sowing and harvest season forecasts. For locally made goods you can offer merchandise, coin or both in native barter. A custom shipment from another town is sold as a whole. Select all the original goods and offer the exact agreed amount. You can use the native currency control or select coin stacks minted by the ordering settlement’s civilization or the merchant’s civilization. Leaving barter keeps the goods available for pickup.

**Where a shop gets its supplies.** Commission a local artisan directly when they have the workplace and inputs. A weaver needs a working loom and suitable thread, which you may supply yourself. Ask a registered shopkeeper about their trading partners to import finished goods or bring in materials for a local job. Every leg needs a recorded exchange or a confirmed supply contract, spare transport capacity and permission to carry the goods. The shop names the source and intermediate settlements and quotes the lot price, freight and estimated date. Public suppliers set aside available stock. Another artisan can quote goods they held or a batch they could make from observed inputs within the past week. The ordering shop pays for imported materials before starting work. A blocked shipment can wait. When a detour is available, return to hear its terms and decide whether to accept. Existing orders retain their agreed pickup terms.

**Fees and credit.** Each end prices the agreed load and route independently using the carrier's locally known reputation, the official's personality and local prosperity. The inspection measures manifest fulfillment and the value actually received. Goods of the specified type and quality can substitute for the original load. If the whole load was lost, you can tell the official so directly. Goods already delivered will still be counted. For a total loss the official pays the local fee, records your account and sends a messenger. The receiving settlement holds off on assigning you another load while an inspection is pending or until a total-loss notice reaches the issuing town. Its assessment changes local credit. A messenger must carry the account back before the issuing town can act on it.

**Several companies at one receiving place.** When the same official checks several reported loads together, each company receives credit in proportion to the matching goods and quality still due. For example, if two manifests call for six and three iron bars and three bars arrive, the companies receive credit for two and one. Any surplus value is shared equally. The town receives each physical item once, and both fees stand as paid.

**Daily supply and demand.** The Adventure economy settles once per game day. Settlements account for population use, production supported by actual inputs and workplaces, projects and market stock. Inventory available today and expected supply by a due date are separate. Confirmed arrivals can reduce duplicate orders. Goods become usable when they are actually received. Recurring needs can produce a one-year supply contract with quarterly deliveries. Specific needs lead to one-off orders. Merchant houses organize their freight around stock, commitments and road conditions. A claimed portion goes to the carrier who accepts it. Other companies can carry the remainder. Free traders earn or lose money at the prices they find on arrival.

**Goods and money.** The depot factor can sell public stock and the original goods entrusted to them for sale. Use native conversation to consign a stack, reclaim unsold goods or collect the actual proceeds. Consigned goods are paid for separately in coin at the agreed price. The buyer pays the house for goods received against the supply contract. The carrier's shopping money and the two carriage fees are separate. Valuable surplus cloth can enter stock while a grain shortage remains outstanding. When you use `k` in a tavern, ask about trade if your conversation partner took part or heard about it.

**Who buys after you leave.** Residents buy for their own needs or for work they are responsible for, subject to local prices and money they are entitled to spend. A merchant house can buy for an existing contract or weigh the destination’s last known prices against return freight, available carrying capacity and expected spoilage. Buyers pay the original asking price and can buy part of a stack. If three of ten pieces sell, return to the original depot to collect payment for three and reclaim the other seven. The house keeps any subsequent profit or loss. Away from the site, each buyer’s share stays attached to the original object until custody can be verified. A successor at the original depot can pay you.

**Travel map and known settlements.** Visible caravans are drawn as purple circles with white borders. The marker follows the company as game time advances and holds its position during a stop. End fast travel on its stretch of road to meet its leader and companions carrying the load. You can speak to them en route and trade during their stop at market. The selected freight manifest shows your own destination as a purple outline. An arrow at the edge points toward it when off-screen. When you accept freight or an artisan order, the sites you were told about enter your adventurer’s knowledge and can appear on the world map.

**Changing modes.** The bridge supports Render’s Living Realms **0.5.1**, **0.5.0** and **0.4.0**. The expanded contract handoff targets 0.5.1. On the same timeline with its economy and logistics enabled, compatible stocks, balances, supply contracts and convoys carry across modes. Contracts retain the current installment’s receipts, unpaid balances and next due date. Fortress-specific orders and cargo still being reconciled follow their existing records. On reclaim, identifiable original deliveries move into reachable fortress stockpiles that accept them. The native inventory count includes those originals. Save to the same timeline when retiring the adventurer and then reclaim or unretire the destination fortress. The DFHack console reports schema and transfer conflicts.

Standalone play can start directly in Adventure Mode. On the first standalone Adventure entry without Living Realms, the economy warms up across the 14 dwarven days leading into game start to dispatch and settle caravans and supply contracts smoothly. The economy advances while playing an adventurer. Fortress Mode receives physical deliveries. Original deadlines follow the world calendar and outstanding installments can be overdue when you return. New agreements use these rules in an existing save.

[Living Realms · Render](https://steamcommunity.com/sharedfiles/filedetails/?id=3848401900)

<!-- repository references -->
[寄售、商队相遇和织工订货验收 / Consignment, caravan encounter and weaver playtest](../../docs/repro/consignment-road-weaver-acceptance.md)

[供货合同与 Living Realms 0.5.1 验收 / Supply contracts and Living Realms 0.5.1 playtest](../../docs/repro/trade-contracts-0.5.1-acceptance.md)

[工匠订货规则](../interaction/reference/residents.md#向居民订货) · [手册索引](../../README.md#插件玩法手册) · [实机验收 / Playtest record](../../docs/repro/trade-orders-acceptance.md) · [Living Realms 0.5.0 往返验证 / Round-trip test](../../docs/repro/living-realms-0.5.0-acceptance.md) · [多文明采买与运输 / Cross-civilization freight playtest](../../docs/repro/multicultural-freight-acceptance.md)
