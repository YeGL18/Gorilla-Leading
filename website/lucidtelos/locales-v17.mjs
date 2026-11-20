import {readFile} from 'node:fs/promises';
import {localeBundle,languageCatalog} from './languages-v14.mjs';

// Reuse the reviewed local website copy and native App theme names. No network translation.
const captions={
 en:'Screenshots retain their captured appearance.', 'zh-hant':'畫面截圖保留當時的外觀。', yue:'畫面截圖保留當時嘅外觀。', 'zh-hans':'屏幕截图保留拍摄时的外观。',
 ja:'スクリーンショットは撮影時の外観です。',ko:'스크린샷은 촬영 당시의 화면입니다.',fr:'Les captures conservent leur apparence d’origine.',de:'Screenshots behalten ihr aufgenommenes Erscheinungsbild.',es:'Las capturas conservan su aspecto original.',pt:'As capturas mantêm o aspeto original.',it:'Le schermate mantengono il loro aspetto originale.',nl:'Schermafbeeldingen behouden hun oorspronkelijke uiterlijk.',pl:'Zrzuty ekranu zachowują swój pierwotny wygląd.',tr:'Ekran görüntüleri çekildikleri görünümü korur.',ru:'Снимки экрана сохраняют исходное оформление.',uk:'Знімки екрана зберігають початкове оформлення.',id:'Tangkapan layar mempertahankan tampilan aslinya.',ms:'Tangkapan skrin mengekalkan rupa asalnya.',th:'ภาพหน้าจอคงรูปลักษณ์ขณะบันทึกไว้',vi:'Ảnh chụp màn hình giữ nguyên giao diện khi chụp.'
};
const daylight={'zh-hant':'時程',yue:'時程','zh-hans':'时程',en:'Daylight',ja:'時の移ろい',ko:'시간의 흐름',fr:'Au fil du jour',de:'Tageslicht',es:'Luz del día',pt:'Luz do dia',it:'Luce del giorno',nl:'Daglicht',pl:'Światło dnia',tr:'Gün ışığı',ru:'Свет дня',uk:'Денне світло',id:'Cahaya siang',ms:'Cahaya siang',th:'แสงตามเวลา',vi:'Ánh sáng trong ngày'};
export const compactFeatureDetails = {
 airport: {
  en:'Enter a flight number for approximate terminal and drop-off guidance. Check the airport or airline for current instructions.',
  'zh-hant':'輸入航班編號，查看客運大樓與落客區的大約位置。當日安排以機場及航空公司指示為準。',
  yue:'輸入航班編號，睇客運大樓同落客區大概喺邊。當日安排以機場同航空公司指示為準。',
  'zh-hans':'输入航班编号，查看航站楼和落客区的大致位置。当天安排以机场及航空公司指示为准。',
  ja:'便名からターミナルと降車エリアのおおよその位置を確認できます。当日は空港や航空会社の案内に従ってください。',
  ko:'항공편명으로 터미널과 하차 구역의 대략적인 위치를 확인하세요. 당일에는 공항과 항공사의 안내를 따라 주세요.',
  fr:'Saisissez le numéro de vol pour situer le terminal et la dépose. Vérifiez les consignes du jour auprès de l’aéroport ou de la compagnie.',
  de:'Flugnummer eingeben und Terminal sowie ungefähre Ausstiegszone anzeigen. Die aktuellen Hinweise von Flughafen und Airline gelten.',
  es:'Introduce el número de vuelo para ubicar la terminal y la zona de bajada. Consulta las indicaciones del aeropuerto o la aerolínea.',
  pt:'Introduza o número do voo para localizar o terminal e a zona de largada. Consulte as indicações atuais do aeroporto ou da companhia.',
  it:'Inserisci il numero di volo per orientarti tra terminal e zone di discesa. Verifica le indicazioni di aeroporto e compagnia aerea.',
  nl:'Voer het vluchtnummer in voor de terminal en afzetzone bij benadering. Volg de actuele aanwijzingen van de luchthaven of luchtvaartmaatschappij.',
  pl:'Wpisz numer lotu, aby sprawdzić terminal i przybliżoną strefę wysiadania. Kieruj się aktualnymi informacjami lotniska lub linii lotniczej.',
  tr:'Uçuş numarasıyla terminali ve yaklaşık indirme alanını bulun. Güncel bilgi için havalimanı veya hava yolu talimatlarına bakın.',
  ru:'Введите номер рейса, чтобы узнать терминал и примерную зону высадки. Уточняйте актуальные указания аэропорта или авиакомпании.',
  uk:'Введіть номер рейсу, щоб дізнатися термінал і приблизне місце висадки. Перевіряйте актуальні вказівки аеропорту чи авіакомпанії.',
  id:'Masukkan nomor penerbangan untuk melihat terminal dan perkiraan zona turun. Ikuti petunjuk terkini dari bandara atau maskapai.',
  ms:'Masukkan nombor penerbangan untuk melihat terminal dan anggaran zon turun. Semak arahan semasa lapangan terbang atau syarikat penerbangan.',
  th:'กรอกหมายเลขเที่ยวบินเพื่อดูอาคารผู้โดยสารและจุดส่งโดยประมาณ โปรดตรวจสอบคำแนะนำล่าสุดจากสนามบินหรือสายการบิน',
  vi:'Nhập số hiệu chuyến bay để xem nhà ga và khu vực trả khách dự kiến. Hãy kiểm tra hướng dẫn mới nhất của sân bay hoặc hãng bay.'
 },
 community: {
  en:'Scan or enter a plate to send a parking reminder. Link your own plate to receive reminders and reply.',
  'zh-hant':'掃描或輸入車牌，傳送泊車提醒。綁定自己的車牌即可接收並回覆提醒。',
  yue:'掃描或輸入車牌就可以發泊車提醒。綁定自己嘅車牌，就可以收提醒同回覆。',
  'zh-hans':'扫描或输入车牌即可发送停车提醒。绑定自己的车牌后可接收并回复提醒。',
  ja:'ナンバーを読み取るか入力して駐車リマインダーを送信。自分のナンバーを登録すると受信や返信もできます。',
  ko:'차량 번호판을 스캔하거나 입력해 주차 알림을 보내세요. 내 번호판을 연결하면 알림을 받고 답장할 수 있습니다.',
  fr:'Scannez ou saisissez une plaque pour envoyer un rappel de stationnement. Associez votre plaque pour recevoir les rappels et y répondre.',
  de:'Kennzeichen scannen oder eingeben, um einen Parkhinweis zu senden. Das eigene Kennzeichen verknüpfen, um Hinweise zu erhalten und zu antworten.',
  es:'Escanea o introduce una matrícula para enviar un aviso de aparcamiento. Vincula la tuya para recibir avisos y responder.',
  pt:'Leia ou introduza uma matrícula para enviar um aviso de estacionamento. Associe a sua para receber avisos e responder.',
  it:'Scansiona o inserisci una targa per inviare un avviso di parcheggio. Associa la tua per ricevere avvisi e rispondere.',
  nl:'Scan of voer een kenteken in om een parkeermelding te sturen. Koppel je eigen kenteken om meldingen te ontvangen en te beantwoorden.',
  pl:'Zeskanuj lub wpisz numer rejestracyjny, aby wysłać przypomnienie o parkowaniu. Powiąż swój numer, aby odbierać wiadomości i odpowiadać.',
  tr:'Park hatırlatması göndermek için plakayı tarayın veya girin. Hatırlatmaları almak ve yanıtlamak için kendi plakanızı bağlayın.',
  ru:'Отсканируйте или введите номер машины, чтобы отправить напоминание о парковке. Привяжите свой номер, чтобы получать сообщения и отвечать.',
  uk:'Відскануйте або введіть номер авто, щоб надіслати нагадування про паркування. Прив’яжіть свій номер, щоб отримувати повідомлення й відповідати.',
  id:'Pindai atau masukkan pelat nomor untuk mengirim pengingat parkir. Tautkan pelat Anda untuk menerima dan membalas pengingat.',
  ms:'Imbas atau masukkan nombor plat untuk menghantar peringatan parkir. Pautkan plat anda untuk menerima dan membalas peringatan.',
  th:'สแกนหรือกรอกทะเบียนรถเพื่อส่งข้อความเตือนเรื่องจอดรถ ผูกทะเบียนของคุณเพื่อรับและตอบกลับข้อความ',
  vi:'Quét hoặc nhập biển số để gửi lời nhắc đỗ xe. Liên kết biển số của bạn để nhận và trả lời lời nhắc.'
 },
 data: {
  en:'Manage saved places and visits, back up or restore trips and photos, and check battery and app performance.',
  'zh-hant':'管理地點與到訪紀錄，備份或還原行程和照片，並查看電量與效能診斷。',
  yue:'管理地點同到訪紀錄，備份或還原行程同相片，亦可以檢查電量同效能。',
  'zh-hans':'管理地点和到访记录，备份或恢复行程和照片，并查看电量及性能诊断。',
  ja:'保存した場所や訪問履歴を管理し、走行記録や写真のバックアップ・復元、バッテリーと動作状況の確認ができます。',
  ko:'저장한 장소와 방문 기록을 관리하고 주행 기록과 사진을 백업하거나 복원하세요. 배터리와 앱 성능도 확인할 수 있습니다.',
  fr:'Gérez vos lieux et visites, sauvegardez ou restaurez les trajets et photos, et vérifiez la batterie et les performances.',
  de:'Gespeicherte Orte und Besuche verwalten, Fahrten und Fotos sichern oder wiederherstellen sowie Akku und Leistung prüfen.',
  es:'Gestiona lugares y visitas, guarda o restaura viajes y fotos, y comprueba el consumo de batería y el rendimiento.',
  pt:'Gira locais e visitas, guarde ou restaure viagens e fotos e verifique a bateria e o desempenho da aplicação.',
  it:'Gestisci luoghi e visite, salva o ripristina viaggi e foto e controlla batteria e prestazioni dell’app.',
  nl:'Beheer plaatsen en bezoeken, maak een back-up van ritten en foto’s of herstel ze, en controleer batterij en prestaties.',
  pl:'Zarządzaj miejscami i wizytami, twórz kopie przejazdów i zdjęć lub je przywracaj oraz sprawdzaj baterię i wydajność.',
  tr:'Yerleri ve ziyaretleri yönetin, yolculukları ve fotoğrafları yedekleyin veya geri yükleyin, pil ve performansı kontrol edin.',
  ru:'Управляйте местами и визитами, сохраняйте и восстанавливайте поездки и фото, проверяйте заряд батареи и производительность.',
  uk:'Керуйте місцями й відвідинами, зберігайте або відновлюйте поїздки й фото та перевіряйте стан батареї й швидкодію.',
  id:'Kelola tempat dan kunjungan, cadangkan atau pulihkan perjalanan dan foto, serta periksa baterai dan kinerja aplikasi.',
  ms:'Urus tempat dan lawatan, sandarkan atau pulihkan perjalanan dan foto, serta semak bateri dan prestasi aplikasi.',
  th:'จัดการสถานที่และประวัติการแวะ สำรองหรือกู้คืนการเดินทางและรูปภาพ และตรวจสอบแบตเตอรี่กับประสิทธิภาพแอป',
  vi:'Quản lý địa điểm và lượt ghé, sao lưu hoặc khôi phục chuyến đi và ảnh, kiểm tra pin và hiệu năng ứng dụng.'
 }
};

export async function localeBundle17(){
 const existing=await localeBundle();
 const data=JSON.parse(existing.slice('window.gorillaLocaleCopy='.length,-1));
 const appKeys=[['到訪記錄','到訪記錄'],['備份與還原','Backup & Restore'],['開車中','開車中'],['視覺主題','Visual Theme'],['光球','Normal Mode'],['時程','時程'],['黑武士','黑武士模式'],['預覽時間','預覽時間'],['深夜','深夜'],['黎明前','黎明前'],['日出','日出'],['日出後','日出後'],['下午','下午'],['黃昏後','傍晚'],['日落','日落']];
 for(const [id] of languageCatalog){
  const appId={'zh-hant':'zh-Hant','zh-hans':'zh-Hans'}[id]||id;
  const raw=await readFile(new URL(`../../GorillaTranslate/Resources/Localization/${appId}.lproj/Localizable.strings`,import.meta.url),'utf8');
  const native=new Map([...raw.matchAll(/^("(?:\\.|[^"\\])*")\s*=\s*("(?:\\.|[^"\\])*");/gm)].map(m=>[JSON.parse(m[1]),JSON.parse(m[2])]));
  for(const [source,key] of appKeys){
   let value=native.get(key);
   if(!value)throw new Error(`Missing native theme label: ${id}/${key}`);
   if(source==='時程'&&daylight[id])value=daylight[id];
   if(source==='黑武士'&&id==='en')value='Black Knight';
   if(source==='光球'&&id==='en')value='Orb';
   data.translations[id].push(value);
  }
  data.translations[id].push(captions[id]);
  for (const copy of Object.values(compactFeatureDetails)) data.translations[id].push(copy[id]);
 }
 data.source.push(...appKeys.map(([source])=>[source,source]),['畫面截圖保留當時嘅外觀。',captions.en,captions['zh-hant']]);
 for (const copy of Object.values(compactFeatureDetails)) data.source.push([copy.yue,copy.en,copy['zh-hant']]);
 for(const [id,rows] of Object.entries(data.translations))if(rows.length!==data.source.length||rows.some(x=>!x))throw new Error(`Incomplete V17 locale ${id}`);
 return `window.gorillaLocaleCopy=${JSON.stringify(data).replaceAll('<','\\u003c')};`;
}
