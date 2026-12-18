import json,random
rng=random.Random(2026)
rows=[]
def add(q,a,ex,options):
    rng.shuffle(options)
    assert len(set(options))==4
    rows.append(dict(subject='math' if len(rows)<150 else 'science',question=q,answers=options,correct=options.index(a),explanation=ex))
for i in range(25):
    x=12+i
    y=3+i%7
    for en,ar,v,why in [
        (f'{x} × {y}',f'{x} × {y}',x*y,f'{x} × {y} = {x*y}'),
        (f'{x*y} ÷ {y}',f'{x*y} ÷ {y}',x,f'{x} × {y} = {x*y}'),
        (f'25% of {4*x}',f'٢٥٪ من {4*x}',x,f'{4*x} ÷ 4 = {x}'),
        (f'Area of a {x} × {y} rectangle',f'مساحة مستطيل أبعاده {x} × {y}',x*y,f'{x} × {y} = {x*y}'),
        (f'Perimeter of a {x} × {y} rectangle',f'محيط مستطيل أبعاده {x} × {y}',2*(x+y),f'2 × ({x} + {y}) = {2*(x+y)}'),
        (f'{x}/10 + 0.{y}',f'{x}/10 + 0.{y}',(x+y)/10,f'({x} + {y}) ÷ 10 = {(x+y)/10}')]:
        add([en,ar],str(v),[why,why],[str(round(v+d,1)) for d in [0,1,-1,2]])
def science(title,groups):
    labels=[]
    for line in groups.split(';'):
        label,items=line.strip().split(':')
        labels.append((label,items.split(',')))
    for label,items in labels:
        for item in filter(bool,items):
            en,ar=item.split('/')
            a,b=label.split('/')
            add([title[0]+' — '+en+'?',title[1]+' — '+ar+'؟'],label,[en+' → '+a,ar+' ← '+b],[label]+rng.sample([v for v,_ in labels if v!=label],3))
science(['State at 25°C and normal pressure','حالة المادة عند ٢٥ درجة مئوية والضغط العادي'],'''
Solid/صلب:gold/ذهب,iron/حديد,salt/ملح,copper/نحاس,quartz/كوارتز,sugar/سكر,aluminium/ألمنيوم,silver/فضة,diamond/ألماس,lead/رصاص;
Liquid/سائل:water/ماء,olive oil/زيت الزيتون,milk/حليب,mercury/زئبق,vinegar/خل,honey/عسل,sunflower oil/زيت دوار الشمس,orange juice/عصير البرتقال,ethanol/إيثانول,liquid soap/صابون سائل;
Gas/غاز:oxygen/أكسجين,neon/نيون,argon/أرغون,carbon dioxide/ثاني أكسيد الكربون,nitrogen/نيتروجين,helium/هيليوم,hydrogen/هيدروجين,methane/ميثان,krypton/كريبتون,xenon/زينون;
Plasma/بلازما:''') 
science(['Which body system','أي جهاز في الجسم'],'''
Digestive/الهضمي:stomach/المعدة,esophagus/المريء,small intestine/الأمعاء الدقيقة,large intestine/الأمعاء الغليظة,salivary glands/الغدد اللعابية;
Respiratory/التنفسي:lungs/الرئتان,trachea/القصبة الهوائية,bronchi/الشعب الهوائية,alveoli/الحويصلات الهوائية,larynx/الحنجرة;
Circulatory/الدوري:heart/القلب,arteries/الشرايين,veins/الأوردة,blood capillaries/الشعيرات الدموية,aorta/الشريان الأبهر;
Nervous/العصبي:brain/الدماغ,spinal cord/الحبل الشوكي,neurons/الخلايا العصبية,cerebellum/المخيخ,optic nerve/العصب البصري;
Skeletal/الهيكلي:skull/الجمجمة,femur/عظم الفخذ,ribs/الأضلاع,vertebrae/الفقرات,kneecap/الرضفة;
Urinary/البولي:kidneys/الكليتان,urinary bladder/المثانة البولية,ureters/الحالبان,urethra/الإحليل,nephrons/الوحدات الكلوية''')
science(['Which space object','أي جرم فضائي'],'''
Earth/الأرض:our home planet/كوكبنا,third planet from the Sun/الكوكب الثالث من الشمس,planet with Africa/كوكب يضم أفريقيا,planet with the Pacific Ocean/كوكب يضم المحيط الهادئ,planet orbited by our Moon/الكوكب الذي يدور حوله قمرنا;
Mars/المريخ:the red planet/الكوكب الأحمر,fourth planet/الكوكب الرابع,planet with Phobos/كوكب يدور حوله فوبوس,planet with Deimos/كوكب يدور حوله ديموس,home of Olympus Mons/موطن جبل أوليمبوس;
Jupiter/المشتري:largest planet/أكبر كوكب,fifth planet/الكوكب الخامس,Great Red Spot/البقعة الحمراء العظيمة,planet with Europa/كوكب يدور حوله يوروبا,planet with Ganymede/كوكب يدور حوله غانيميد;
Saturn/زحل:sixth planet/الكوكب السادس,second largest planet/ثاني أكبر كوكب,most prominent ring system/أوضح نظام حلقات,planet with Titan/كوكب يدور حوله تيتان,least dense planet/أقل الكواكب كثافة;
Mercury/عطارد:smallest planet/أصغر كوكب,closest planet to the Sun/أقرب كوكب للشمس,shortest planetary year/أقصر سنة كوكبية,first planet from the Sun/أول كوكب من الشمس,planet with an 88 Earth day year/سنة كوكبية من ٨٨ يوما أرضيا;
Sun/الشمس:nearest star/أقرب نجم,center of our solar system/مركز مجموعتنا الشمسية,source of daylight/مصدر ضوء النهار,star Earth orbits/النجم الذي تدور حوله الأرض,largest body in our solar system/أكبر جرم في مجموعتنا الشمسية''')
science(['Identify the simple machine','حدد الآلة البسيطة'],'''
Lever/رافعة:seesaw/أرجوحة التوازن,crowbar/عتلة,bottle opener/فتاحة أغطية الزجاجات,tweezers/ملقط,claw pulling a nail/مخلب مطرقة ينزع مسمارا;
Pulley/بكرة:flagpole rope wheel/عجلة حبل العلم,well rope wheel/عجلة حبل البئر,crane cable wheel/عجلة حبل الرافعة,grooved wheel lifting a bucket by rope/عجلة محززة ترفع دلوا بحبل,curtain cord wheel/عجلة حبل الستارة;
Wedge/إسفين:axe blade/شفرة فأس,knife edge/حد سكين,doorstop wedge/وتد باب,chisel tip/رأس إزميل,nail tip/طرف مسمار;
Inclined plane/سطح مائل:wheelchair ramp/منحدر كرسي متحرك,loading ramp/منحدر تحميل,playground slide/زحليقة,sloping road/طريق منحدر,sloped plank for lifting boxes/لوح مائل لرفع الصناديق;
Screw/برغي:threaded bolt/مسمار ملولب,jar lid threads/سن غطاء مرطبان,corkscrew spiral/لولب فتاحة الفلين,spiral ramp around a cylinder/سطح مائل يلتف حول أسطوانة,threaded light bulb base/قاعدة مصباح ملولبة;
Wheel and axle/عجلة ومحور:round doorknob/مقبض باب دوار,steering wheel/مقود سيارة,bicycle front wheel/عجلة دراجة أمامية,screwdriver handle with shaft/مقبض مفك وساقه,pizza cutter wheel/عجلة قاطع البيتزا''')
science(['Role in an ecosystem','الدور في النظام البيئي'],'''
Producer by photosynthesis/منتج بالبناء الضوئي:date palm/نخلة,grass/عشب,cactus/صبار,olive tree/شجرة زيتون,mangrove tree/شجرة قرم,wheat plant/نبات القمح,green algae/طحالب خضراء,sunflower/دوار الشمس,acacia/أكاسيا,sea grass/عشب بحري;
Herbivore/آكل أعشاب:camel/جمل,gazelle/غزال,rabbit/أرنب,sheep/خروف,goat/ماعز,cow/بقرة,horse/حصان,zebra/حمار وحشي,giraffe/زرافة,elephant/فيل;
Carnivore/آكل لحوم:lion/أسد,tiger/ببر,falcon/صقر,cheetah/فهد,leopard/نمر,snake/ثعبان,owl/بومة,crocodile/تمساح,great white shark/قرش أبيض كبير,spider/عنكبوت;
Decomposer/محلل:''')
assert len(rows)==300 and len(set(r['question'][0] for r in rows))==300
open('questions.json','w').write(json.dumps(rows,ensure_ascii=False,indent=1)+'\n')
