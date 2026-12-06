// import 'package:flutter/material.dart';
// import 'package:cloud_firestore/cloud_firestore.dart';
// import 'doctor_profile.dart';
// import 'package:intl/intl.dart';

// class DoctorRegistrationPage extends StatefulWidget {
//   final String userName;
//   final String email;

//   const DoctorRegistrationPage({
//     super.key,
//     required this.userName,
//     required this.email,
//   });

//   @override
//   _DoctorRegistrationPageState createState() => _DoctorRegistrationPageState();
// }

// class _DoctorRegistrationPageState extends State<DoctorRegistrationPage> {
//   final _formKey = GlobalKey<FormState>();
//   final TextEditingController _fullNameController = TextEditingController();
//   final TextEditingController _specialtyController = TextEditingController();
//   final TextEditingController _locationController = TextEditingController();
//   final TextEditingController _ageController = TextEditingController();
//   final TextEditingController _mobileController = TextEditingController();

//   List<String> allDays = [
//     "Monday",
//     "Tuesday",
//     "Wednesday",
//     "Thursday",
//     "Friday",
//     "Saturday",
//     "Sunday",
//   ];
//   List<bool> daySelection = List.generate(7, (index) => false);

//   List<String> allSlots = [
//     "9:00 AM",
//     "10:00 AM",
//     "11:00 AM",
//     "12:00 PM",
//     "1:00 PM",
//     "2:00 PM",
//     "3:00 PM",
//     "4:00 PM",
//     "5:00 PM",
//     "6:00 PM",
//     "7:00 PM",
//     "8:00 PM",
//   ];
//   List<bool> slotSelection = List.generate(12, (index) => false);

//   // Calendar-related fields
//   DateTime _currentMonth = DateTime.now();
//   List<DateTime> _selectedDates = [];
//   final DateTime _today = DateTime.now(); // e.g., April 7, 2025, 8:00 PM

//   bool _isLoading = false;

//   Future<void> registerDoctor() async {
//     if (_formKey.currentState!.validate()) {
//       if (!daySelection.contains(true)) {
//         ScaffoldMessenger.of(context).showSnackBar(
//           SnackBar(
//             content: const Text("Please select at least one available day"),
//             backgroundColor: Colors.red[700],
//             behavior: SnackBarBehavior.floating,
//             shape: RoundedRectangleBorder(
//               borderRadius: BorderRadius.circular(8),
//             ),
//           ),
//         );
//         return;
//       }

//       if (!slotSelection.contains(true)) {
//         ScaffoldMessenger.of(context).showSnackBar(
//           SnackBar(
//             content: const Text("Please select at least one time slot"),
//             backgroundColor: Colors.red[700],
//             behavior: SnackBarBehavior.floating,
//             shape: RoundedRectangleBorder(
//               borderRadius: BorderRadius.circular(8),
//             ),
//           ),
//         );
//         return;
//       }

//       if (_selectedDates.isEmpty) {
//         ScaffoldMessenger.of(context).showSnackBar(
//           SnackBar(
//             content: const Text("Please select at least one available date"),
//             backgroundColor: Colors.red[700],
//             behavior: SnackBarBehavior.floating,
//             shape: RoundedRectangleBorder(
//               borderRadius: BorderRadius.circular(8),
//             ),
//           ),
//         );
//         return;
//       }

//       setState(() => _isLoading = true);

//       List<Map<String, dynamic>> availableSlots = [];
//       for (int i = 0; i < allSlots.length; i++) {
//         if (slotSelection[i]) {
//           availableSlots.add({"time": allSlots[i], "isBooked": false});
//         }
//       }

//       List<String> selectedDays = [];
//       for (int i = 0; i < allDays.length; i++) {
//         if (daySelection[i]) {
//           selectedDays.add(allDays[i]);
//         }
//       }

//       try {
//         DocumentReference docRef = await FirebaseFirestore.instance
//             .collection('doctors')
//             .add({
//               "email": widget.email,
//               "fullName": _fullNameController.text.trim(),
//               "specialty": _specialtyController.text.trim(),
//               "location": _locationController.text.trim(),
//               "age": int.parse(_ageController.text.trim()),
//               "mobile": _mobileController.text.trim(),
//               "availableDays": selectedDays,
//               "availableSlots": availableSlots,
//               "availableDates":
//                   _selectedDates.map((date) => date.toIso8601String()).toList(),
//               "createdAt": FieldValue.serverTimestamp(),
//             });

//         ScaffoldMessenger.of(context).showSnackBar(
//           SnackBar(
//             content: const Row(
//               children: [
//                 Icon(Icons.check_circle, color: Colors.white),
//                 SizedBox(width: 8),
//                 Text("Doctor Registered Successfully"),
//               ],
//             ),
//             backgroundColor: Colors.blue[600],
//             behavior: SnackBarBehavior.floating,
//             shape: RoundedRectangleBorder(
//               borderRadius: BorderRadius.circular(8),
//             ),
//             duration: const Duration(seconds: 2),
//           ),
//         );

//         _clearForm();

//         Navigator.pushReplacement(
//           context,
//           MaterialPageRoute(
//             builder: (context) => DoctorProfilePage(doctorId: docRef.id),
//           ),
//         );
//       } catch (e) {
//         ScaffoldMessenger.of(context).showSnackBar(
//           SnackBar(
//             content: Text("Error: ${e.toString()}"),
//             backgroundColor: Colors.red[700],
//             behavior: SnackBarBehavior.floating,
//             shape: RoundedRectangleBorder(
//               borderRadius: BorderRadius.circular(8),
//             ),
//           ),
//         );
//       } finally {
//         setState(() => _isLoading = false);
//       }
//     }
//   }

//   void _clearForm() {
//     _fullNameController.clear();
//     _specialtyController.clear();
//     _locationController.clear();
//     _ageController.clear();
//     _mobileController.clear();
//     setState(() {
//       daySelection = List.generate(7, (index) => false);
//       slotSelection = List.generate(12, (index) => false);
//       _selectedDates = [];
//       _currentMonth = DateTime.now();
//     });
//   }

//   // Helper function to parse time slot to DateTime for comparison
//   DateTime _parseTimeSlot(String timeSlot, DateTime date) {
//     final timeFormat = DateFormat('h:mm a');
//     final parsedTime = timeFormat.parse(timeSlot);
//     return DateTime(
//       date.year,
//       date.month,
//       date.day,
//       parsedTime.hour,
//       parsedTime.minute,
//     );
//   }

//   // Check if there are any future slots available today
//   bool _hasFutureSlotsToday() {
//     final now = DateTime.now();
//     return allSlots.any((slot) {
//       final slotTime = _parseTimeSlot(slot, _today);
//       return slotTime.isAfter(now);
//     });
//   }

//   @override
//   Widget build(BuildContext context) {
//     return Scaffold(
//       backgroundColor: Colors.grey[100],
//       appBar: AppBar(
//         backgroundColor: Colors.white,
//         elevation: 1,
//         title: Text(
//           "Doctor Registration",
//           style: TextStyle(
//             color: Colors.blue[800],
//             fontSize: 20,
//             fontWeight: FontWeight.w600,
//           ),
//         ),
//         centerTitle: true,
//         leading: IconButton(
//           icon: Icon(Icons.arrow_back_ios, color: Colors.blue[600]),
//           onPressed: () => Navigator.pop(context),
//         ),
//       ),
//       body: Stack(
//         children: [
//           SingleChildScrollView(
//             padding: const EdgeInsets.fromLTRB(16, 24, 16, 100),
//             child: Form(
//               key: _formKey,
//               child: Column(
//                 crossAxisAlignment: CrossAxisAlignment.start,
//                 children: [
//                   Text(
//                     "Doctor Details",
//                     style: TextStyle(
//                       fontSize: 18,
//                       fontWeight: FontWeight.w600,
//                       color: Colors.blue[800],
//                     ),
//                   ),
//                   const SizedBox(height: 16),
//                   _buildTextField(
//                     controller: _fullNameController,
//                     label: "Full Name",
//                     icon: Icons.person_outline,
//                     validator: (value) {
//                       if (value == null || value.trim().isEmpty) {
//                         return "Please enter full name";
//                       }
//                       if (!RegExp(r'^[a-zA-Z\s]+$').hasMatch(value)) {
//                         return "Name should only contain letters and spaces";
//                       }
//                       if (value.trim().length < 3) {
//                         return "Name must be at least 3 characters long";
//                       }
//                       return null;
//                     },
//                   ),
//                   const SizedBox(height: 16),
//                   _buildTextField(
//                     controller: _specialtyController,
//                     label: "Specialty",
//                     icon: Icons.medical_services_outlined,
//                     validator: (value) {
//                       if (value == null || value.trim().isEmpty) {
//                         return "Please enter specialty";
//                       }
//                       if (value.trim().length < 3) {
//                         return "Specialty must be at least 3 characters long";
//                       }
//                       return null;
//                     },
//                   ),
//                   const SizedBox(height: 16),
//                   _buildTextField(
//                     controller: _locationController,
//                     label: "Practice Location",
//                     icon: Icons.location_on_outlined,
//                     validator: (value) {
//                       if (value == null || value.trim().isEmpty) {
//                         return "Please enter practice location";
//                       }
//                       if (value.trim().length < 5) {
//                         return "Location must be at least 5 characters long";
//                       }
//                       return null;
//                     },
//                   ),
//                   const SizedBox(height: 16),
//                   Row(
//                     children: [
//                       Expanded(
//                         flex: 2,
//                         child: _buildTextField(
//                           controller: _ageController,
//                           label: "Age",
//                           icon: Icons.calendar_today_outlined,
//                           keyboardType: TextInputType.number,
//                           validator: (value) {
//                             if (value == null || value.trim().isEmpty) {
//                               return "Please enter age";
//                             }
//                             int? age = int.tryParse(value);
//                             if (age == null) {
//                               return "Please enter a valid number";
//                             }
//                             if (age < 25 || age > 100) {
//                               return "Age must be between 25 and 100";
//                             }
//                             return null;
//                           },
//                         ),
//                       ),
//                       const SizedBox(width: 16),
//                       Expanded(
//                         flex: 3,
//                         child: _buildTextField(
//                           controller: _mobileController,
//                           label: "Contact Number",
//                           icon: Icons.phone_outlined,
//                           keyboardType: TextInputType.phone,
//                           validator: (value) {
//                             if (value == null || value.trim().isEmpty) {
//                               return "Please enter contact number";
//                             }
//                             if (!RegExp(r'^\d{10}$').hasMatch(value)) {
//                               return "Please enter a valid 10-digit number";
//                             }
//                             return null;
//                           },
//                         ),
//                       ),
//                     ],
//                   ),
//                   const SizedBox(height: 24),
//                   Text(
//                     "Availability Schedule",
//                     style: TextStyle(
//                       fontSize: 18,
//                       fontWeight: FontWeight.w600,
//                       color: Colors.blue[800],
//                     ),
//                   ),
//                   const SizedBox(height: 16),
//                   Container(
//                     padding: const EdgeInsets.all(16),
//                     decoration: BoxDecoration(
//                       color: Colors.white,
//                       borderRadius: BorderRadius.circular(12),
//                       border: Border.all(color: Colors.grey[300]!),
//                     ),
//                     child: Column(
//                       crossAxisAlignment: CrossAxisAlignment.start,
//                       children: [
//                         Text(
//                           "Select Available Days",
//                           style: TextStyle(
//                             fontSize: 16,
//                             fontWeight: FontWeight.w500,
//                             color: Colors.grey[800],
//                           ),
//                         ),
//                         const SizedBox(height: 12),
//                         Wrap(
//                           spacing: 8.0,
//                           runSpacing: 8.0,
//                           children: List.generate(allDays.length, (index) {
//                             return GestureDetector(
//                               onTap: () {
//                                 setState(() {
//                                   daySelection[index] = !daySelection[index];
//                                   if (!daySelection[index]) {
//                                     _selectedDates.removeWhere(
//                                       (date) =>
//                                           DateFormat('EEEE').format(date) ==
//                                           allDays[index],
//                                     );
//                                   }
//                                 });
//                               },
//                               child: AnimatedContainer(
//                                 duration: const Duration(milliseconds: 200),
//                                 padding: const EdgeInsets.symmetric(
//                                   vertical: 10,
//                                   horizontal: 16,
//                                 ),
//                                 decoration: BoxDecoration(
//                                   color:
//                                       daySelection[index]
//                                           ? Colors.blue[500]
//                                           : Colors.white,
//                                   borderRadius: BorderRadius.circular(8),
//                                   border: Border.all(
//                                     color:
//                                         daySelection[index]
//                                             ? Colors.blue[500]!
//                                             : Colors.grey[300]!,
//                                   ),
//                                 ),
//                                 child: Text(
//                                   allDays[index],
//                                   style: TextStyle(
//                                     fontSize: 14,
//                                     color:
//                                         daySelection[index]
//                                             ? Colors.white
//                                             : Colors.grey[800],
//                                     fontWeight: FontWeight.w500,
//                                   ),
//                                 ),
//                               ),
//                             );
//                           }),
//                         ),
//                         const SizedBox(height: 24),
//                         Text(
//                           "Select Available Dates",
//                           style: TextStyle(
//                             fontSize: 16,
//                             fontWeight: FontWeight.w500,
//                             color: Colors.grey[800],
//                           ),
//                         ),
//                         const SizedBox(height: 12),
//                         _buildCalendar(),
//                         const SizedBox(height: 24),
//                         Text(
//                           "Select Available Time Slots",
//                           style: TextStyle(
//                             fontSize: 16,
//                             fontWeight: FontWeight.w500,
//                             color: Colors.grey[800],
//                           ),
//                         ),
//                         const SizedBox(height: 12),
//                         Column(
//                           children: List.generate(3, (rowIndex) {
//                             return Padding(
//                               padding: const EdgeInsets.only(bottom: 8.0),
//                               child: Row(
//                                 children: List.generate(4, (colIndex) {
//                                   int index = rowIndex * 4 + colIndex;
//                                   final slotTime = allSlots[index];
//                                   final now = DateTime.now();

//                                   // Check if today is selected and if the slot has passed
//                                   bool isTodaySelected = _selectedDates.any(
//                                     (d) =>
//                                         d.year == _today.year &&
//                                         d.month == _today.month &&
//                                         d.day == _today.day,
//                                   );
//                                   bool isPastSlot = false;
//                                   if (isTodaySelected) {
//                                     final slotDateTime = _parseTimeSlot(
//                                       slotTime,
//                                       _today,
//                                     );
//                                     isPastSlot = slotDateTime.isBefore(now);
//                                   }

//                                   return Expanded(
//                                     child: Padding(
//                                       padding: EdgeInsets.only(
//                                         right: colIndex < 3 ? 8.0 : 0,
//                                       ),
//                                       child: GestureDetector(
//                                         onTap:
//                                             isPastSlot
//                                                 ? null
//                                                 : () {
//                                                   setState(() {
//                                                     slotSelection[index] =
//                                                         !slotSelection[index];
//                                                   });
//                                                 },
//                                         child: AnimatedContainer(
//                                           duration: const Duration(
//                                             milliseconds: 200,
//                                           ),
//                                           padding: const EdgeInsets.symmetric(
//                                             vertical: 10,
//                                           ),
//                                           decoration: BoxDecoration(
//                                             color:
//                                                 slotSelection[index]
//                                                     ? Colors.blue[500]
//                                                     : Colors.white,
//                                             borderRadius: BorderRadius.circular(
//                                               8,
//                                             ),
//                                             border: Border.all(
//                                               color:
//                                                   isPastSlot
//                                                       ? Colors.grey[200]!
//                                                       : slotSelection[index]
//                                                       ? Colors.blue[500]!
//                                                       : Colors.grey[300]!,
//                                             ),
//                                           ),
//                                           child: Center(
//                                             child: Text(
//                                               slotTime,
//                                               style: TextStyle(
//                                                 fontSize: 14,
//                                                 color:
//                                                     isPastSlot
//                                                         ? Colors.grey[400]
//                                                         : slotSelection[index]
//                                                         ? Colors.white
//                                                         : Colors.grey[800],
//                                                 fontWeight: FontWeight.w500,
//                                               ),
//                                             ),
//                                           ),
//                                         ),
//                                       ),
//                                     ),
//                                   );
//                                 }),
//                               ),
//                             );
//                           }),
//                         ),
//                       ],
//                     ),
//                   ),
//                   const SizedBox(height: 24),
//                 ],
//               ),
//             ),
//           ),
//           Positioned(
//             left: 16,
//             right: 16,
//             bottom: 16,
//             child: ElevatedButton(
//               onPressed: _isLoading ? null : registerDoctor,
//               style: ElevatedButton.styleFrom(
//                 backgroundColor: Colors.blue[500],
//                 disabledBackgroundColor: Colors.blue[200],
//                 padding: const EdgeInsets.symmetric(vertical: 16),
//                 shape: RoundedRectangleBorder(
//                   borderRadius: BorderRadius.circular(12),
//                 ),
//                 elevation: 3,
//               ),
//               child:
//                   _isLoading
//                       ? const SizedBox(
//                         height: 20,
//                         width: 20,
//                         child: CircularProgressIndicator(
//                           color: Colors.white,
//                           strokeWidth: 2,
//                         ),
//                       )
//                       : const Text(
//                         "Submit Registration",
//                         style: TextStyle(
//                           fontSize: 16,
//                           fontWeight: FontWeight.w600,
//                           color: Colors.white,
//                         ),
//                       ),
//             ),
//           ),
//         ],
//       ),
//     );
//   }

//   Widget _buildTextField({
//     required TextEditingController controller,
//     required String label,
//     required IconData icon,
//     TextInputType? keyboardType,
//     String? Function(String?)? validator,
//   }) {
//     return TextFormField(
//       controller: controller,
//       keyboardType: keyboardType,
//       decoration: InputDecoration(
//         labelText: label,
//         prefixIcon: Icon(icon, color: Colors.blue[600]),
//         filled: true,
//         fillColor: Colors.white,
//         border: OutlineInputBorder(
//           borderRadius: BorderRadius.circular(12),
//           borderSide: BorderSide(color: Colors.grey[300]!),
//         ),
//         enabledBorder: OutlineInputBorder(
//           borderRadius: BorderRadius.circular(12),
//           borderSide: BorderSide(color: Colors.grey[300]!),
//         ),
//         focusedBorder: OutlineInputBorder(
//           borderRadius: BorderRadius.circular(12),
//           borderSide: BorderSide(color: Colors.blue[600]!, width: 2),
//         ),
//         errorBorder: OutlineInputBorder(
//           borderRadius: BorderRadius.circular(12),
//           borderSide: BorderSide(color: Colors.red[700]!, width: 1),
//         ),
//         focusedErrorBorder: OutlineInputBorder(
//           borderRadius: BorderRadius.circular(12),
//           borderSide: BorderSide(color: Colors.red[700]!, width: 2),
//         ),
//         labelStyle: TextStyle(color: Colors.grey[600]),
//         contentPadding: const EdgeInsets.symmetric(
//           vertical: 16,
//           horizontal: 12,
//         ),
//       ),
//       validator: validator,
//       style: TextStyle(color: Colors.grey[800], fontWeight: FontWeight.w500),
//     );
//   }

//   Widget _buildCalendar() {
//     final firstDayOfMonth = DateTime(
//       _currentMonth.year,
//       _currentMonth.month,
//       1,
//     );
//     final daysInMonth =
//         DateTime(_currentMonth.year, _currentMonth.month + 1, 0).day;
//     final firstDayWeekday = firstDayOfMonth.weekday % 7; // Sunday as 0

//     List<String> selectedDays = [];
//     for (int i = 0; i < allDays.length; i++) {
//       if (daySelection[i]) {
//         selectedDays.add(allDays[i]);
//       }
//     }

//     int totalSlots = firstDayWeekday + daysInMonth;
//     int weeks = (totalSlots / 7).ceil();

//     return Container(
//       padding: const EdgeInsets.all(10),
//       decoration: BoxDecoration(
//         color: Colors.white,
//         borderRadius: BorderRadius.circular(12),
//         border: Border.all(color: Colors.grey[300]!),
//       ),
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.center,
//         children: [
//           Row(
//             mainAxisAlignment: MainAxisAlignment.spaceBetween,
//             children: [
//               IconButton(
//                 icon: const Icon(Icons.arrow_back_ios, size: 16),
//                 onPressed: () {
//                   setState(() {
//                     _currentMonth = DateTime(
//                       _currentMonth.year,
//                       _currentMonth.month - 1,
//                       1,
//                     );
//                   });
//                 },
//               ),
//               Text(
//                 DateFormat('MMMM yyyy').format(_currentMonth),
//                 style: const TextStyle(
//                   fontSize: 16,
//                   fontWeight: FontWeight.bold,
//                 ),
//               ),
//               IconButton(
//                 icon: const Icon(Icons.arrow_forward_ios, size: 16),
//                 onPressed: () {
//                   setState(() {
//                     _currentMonth = DateTime(
//                       _currentMonth.year,
//                       _currentMonth.month + 1,
//                       1,
//                     );
//                   });
//                 },
//               ),
//             ],
//           ),
//           const SizedBox(height: 10),
//           Row(
//             mainAxisAlignment: MainAxisAlignment.spaceEvenly,
//             children: const [
//               SizedBox(
//                 width: 40,
//                 child: Center(
//                   child: Text(
//                     'Sun',
//                     style: TextStyle(fontWeight: FontWeight.w500),
//                   ),
//                 ),
//               ),
//               SizedBox(
//                 width: 40,
//                 child: Center(
//                   child: Text(
//                     'Mon',
//                     style: TextStyle(fontWeight: FontWeight.w500),
//                   ),
//                 ),
//               ),
//               SizedBox(
//                 width: 40,
//                 child: Center(
//                   child: Text(
//                     'Tue',
//                     style: TextStyle(fontWeight: FontWeight.w500),
//                   ),
//                 ),
//               ),
//               SizedBox(
//                 width: 40,
//                 child: Center(
//                   child: Text(
//                     'Wed',
//                     style: TextStyle(fontWeight: FontWeight.w500),
//                   ),
//                 ),
//               ),
//               SizedBox(
//                 width: 40,
//                 child: Center(
//                   child: Text(
//                     'Thu',
//                     style: TextStyle(fontWeight: FontWeight.w500),
//                   ),
//                 ),
//               ),
//               SizedBox(
//                 width: 40,
//                 child: Center(
//                   child: Text(
//                     'Fri',
//                     style: TextStyle(fontWeight: FontWeight.w500),
//                   ),
//                 ),
//               ),
//               SizedBox(
//                 width: 40,
//                 child: Center(
//                   child: Text(
//                     'Sat',
//                     style: TextStyle(fontWeight: FontWeight.w500),
//                   ),
//                 ),
//               ),
//             ],
//           ),
//           const SizedBox(height: 10),
//           Column(
//             children: List.generate(weeks, (weekIndex) {
//               return Padding(
//                 padding: const EdgeInsets.only(bottom: 4.0),
//                 child: Row(
//                   mainAxisAlignment: MainAxisAlignment.spaceEvenly,
//                   children: List.generate(7, (dayIndex) {
//                     int dayOffset =
//                         weekIndex * 7 + dayIndex - firstDayWeekday + 1;
//                     if (dayOffset <= 0 || dayOffset > daysInMonth) {
//                       return const SizedBox(width: 40, height: 40);
//                     }

//                     final currentDate = DateTime(
//                       _currentMonth.year,
//                       _currentMonth.month,
//                       dayOffset,
//                     );
//                     final dayName = DateFormat('EEEE').format(currentDate);
//                     final isSelectable = selectedDays.contains(dayName);
//                     final isPastDate = currentDate.isBefore(
//                       DateTime(_today.year, _today.month, _today.day),
//                     );
//                     final isToday =
//                         currentDate.day == _today.day &&
//                         currentDate.month == _today.month &&
//                         currentDate.year == _today.year;
//                     final isSelectableToday = isToday && _hasFutureSlotsToday();
//                     final isSelected = _selectedDates.any(
//                       (d) =>
//                           d.day == currentDate.day &&
//                           d.month == currentDate.month &&
//                           d.year == currentDate.year,
//                     );

//                     return GestureDetector(
//                       onTap:
//                           (isSelectable && !isPastDate) || isSelectableToday
//                               ? () {
//                                 setState(() {
//                                   if (isSelected) {
//                                     _selectedDates.removeWhere(
//                                       (d) =>
//                                           d.day == currentDate.day &&
//                                           d.month == currentDate.month &&
//                                           d.year == currentDate.year,
//                                     );
//                                   } else {
//                                     _selectedDates.add(currentDate);
//                                   }
//                                 });
//                               }
//                               : null,
//                       child: SizedBox(
//                         width: 40,
//                         height: 40,
//                         child: Container(
//                           decoration: BoxDecoration(
//                             color:
//                                 isSelected
//                                     ? Colors.blue[500]
//                                     : Colors.transparent,
//                             shape: BoxShape.circle,
//                             border: Border.all(
//                               color:
//                                   (isSelectable && !isPastDate) ||
//                                           isSelectableToday
//                                       ? Colors.grey[400]!
//                                       : Colors.grey[200]!,
//                             ),
//                           ),
//                           child: Center(
//                             child: Text(
//                               '$dayOffset',
//                               style: TextStyle(
//                                 color:
//                                     isSelected
//                                         ? Colors.white
//                                         : isPastDate && !isSelectableToday
//                                         ? Colors.grey[400]
//                                         : isSelectable || isSelectableToday
//                                         ? Colors.black
//                                         : Colors.grey[400],
//                                 fontWeight: FontWeight.w500,
//                               ),
//                             ),
//                           ),
//                         ),
//                       ),
//                     );
//                   }),
//                 ),
//               );
//             }),
//           ),
//           const SizedBox(height: 10),
//           Text(
//             'Selected Dates: ${_selectedDates.map((d) => DateFormat('MMM d, yyyy').format(d)).join(', ')}',
//             style: const TextStyle(fontSize: 12, color: Colors.grey),
//           ),
//         ],
//       ),
//     );
//   }
// }
import 'package:flutter/material.dart';
import 'package:flutter_application_pharmacy/services/supabase_service.dart';
import 'doctor_profile.dart';
import 'package:intl/intl.dart';

class DoctorRegistrationPage extends StatefulWidget {
  final String userName;
  final String email;

  const DoctorRegistrationPage({
    super.key,
    required this.userName,
    required this.email,
  });

  @override
  _DoctorRegistrationPageState createState() => _DoctorRegistrationPageState();
}

class _DoctorRegistrationPageState extends State<DoctorRegistrationPage> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _fullNameController = TextEditingController();
  final TextEditingController _specialtyController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();
  final TextEditingController _ageController = TextEditingController();
  final TextEditingController _mobileController = TextEditingController();

  List<String> allDays = [
    "Monday",
    "Tuesday",
    "Wednesday",
    "Thursday",
    "Friday",
    "Saturday",
    "Sunday",
  ];
  List<bool> daySelection = List.generate(7, (index) => false);

  List<String> allSlots = [
    "9:00 AM",
    "10:00 AM",
    "11:00 AM",
    "12:00 PM",
    "1:00 PM",
    "2:00 PM",
    "3:00 PM",
    "4:00 PM",
    "5:00 PM",
    "6:00 PM",
    "7:00 PM",
    "8:00 PM",
  ];
  List<bool> slotSelection = List.generate(12, (index) => false);

  // Calendar-related fields
  DateTime _currentMonth = DateTime.now();
  List<DateTime> _selectedDates = [];
  final DateTime _today = DateTime.now();

  bool _isLoading = false;

  Future<void> registerDoctor() async {
    if (_formKey.currentState!.validate()) {
      if (!daySelection.contains(true)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Please select at least one available day"),
            backgroundColor: Colors.red[700],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
        return;
      }

      if (!slotSelection.contains(true)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Please select at least one time slot"),
            backgroundColor: Colors.red[700],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
        return;
      }

      if (_selectedDates.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text("Please select at least one available date"),
            backgroundColor: Colors.red[700],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
        return;
      }

      setState(() => _isLoading = true);

      List<Map<String, dynamic>> availableSlots = [];
      for (int i = 0; i < allSlots.length; i++) {
        if (slotSelection[i]) {
          availableSlots.add({"time": allSlots[i], "isBooked": false});
        }
      }

      Map<String, dynamic> availableSlotsByDate = {};
      for (var date in _selectedDates) {
        availableSlotsByDate[date.toIso8601String().split('T')[0]] =
            availableSlots;
      }

      List<String> selectedDays = [];
      for (int i = 0; i < allDays.length; i++) {
        if (daySelection[i]) {
          selectedDays.add(allDays[i]);
        }
      }

      try {
        final inserted = await supabaseService.client?.from('doctors').insert({
          "email": widget.email,
          "name": _fullNameController.text.trim(),
          "fullName": _fullNameController.text.trim(),
          "specialty": _specialtyController.text.trim(),
          "location": _locationController.text.trim(),
          "age": int.parse(_ageController.text.trim()),
          "mobile": _mobileController.text.trim(),
          "availableDays": selectedDays,
          "availableSlotsByDate": availableSlotsByDate,
          "availableDates":
              _selectedDates.map((date) => date.toIso8601String()).toList(),
          "createdAt": DateTime.now().toUtc().toIso8601String(),
        }).select('id').maybeSingle();

        final doctorId = inserted?['id']?.toString() ?? 'doc_${DateTime.now().millisecondsSinceEpoch}';

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white),
                SizedBox(width: 8),
                Text("Doctor Registered Successfully"),
              ],
            ),
            backgroundColor: Colors.blue[600],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            duration: const Duration(seconds: 2),
          ),
        );

        _clearForm();

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => DoctorProfilePage(doctorId: doctorId),
          ),
        );
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Error: ${e.toString()}"),
            backgroundColor: Colors.red[700],
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
      } finally {
        setState(() => _isLoading = false);
      }
    }
  }

  void _clearForm() {
    _fullNameController.clear();
    _specialtyController.clear();
    _locationController.clear();
    _ageController.clear();
    _mobileController.clear();
    setState(() {
      daySelection = List.generate(7, (index) => false);
      slotSelection = List.generate(12, (index) => false);
      _selectedDates = [];
      _currentMonth = DateTime.now();
    });
  }

  // Helper function to parse time slot to DateTime for comparison
  DateTime _parseTimeSlot(String timeSlot, DateTime date) {
    final timeFormat = DateFormat('h:mm a');
    final parsedTime = timeFormat.parse(timeSlot);
    return DateTime(
      date.year,
      date.month,
      date.day,
      parsedTime.hour,
      parsedTime.minute,
    );
  }

  // Check if there are any future slots available today
  bool _hasFutureSlotsToday() {
    final now = DateTime.now();
    return allSlots.any((slot) {
      final slotTime = _parseTimeSlot(slot, _today);
      return slotTime.isAfter(now);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        title: Text(
          "Doctor Registration",
          style: TextStyle(
            color: Colors.blue[800],
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios, color: Colors.blue[600]),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 100),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Doctor Details",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.blue[800],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildTextField(
                    controller: _fullNameController,
                    label: "Full Name",
                    icon: Icons.person_outline,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return "Please enter full name";
                      }
                      if (!RegExp(r'^[a-zA-Z\s]+$').hasMatch(value)) {
                        return "Name should only contain letters and spaces";
                      }
                      if (value.trim().length < 3) {
                        return "Name must be at least 3 characters long";
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  _buildTextField(
                    controller: _specialtyController,
                    label: "Specialty",
                    icon: Icons.medical_services_outlined,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return "Please enter specialty";
                      }
                      if (value.trim().length < 3) {
                        return "Specialty must be at least 3 characters long";
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  _buildTextField(
                    controller: _locationController,
                    label: "Practice Location",
                    icon: Icons.location_on_outlined,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return "Please enter practice location";
                      }
                      if (value.trim().length < 5) {
                        return "Location must be at least 5 characters long";
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: _buildTextField(
                          controller: _ageController,
                          label: "Age",
                          icon: Icons.calendar_today_outlined,
                          keyboardType: TextInputType.number,
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return "Please enter age";
                            }
                            int? age = int.tryParse(value);
                            if (age == null) {
                              return "Please enter a valid number";
                            }
                            if (age < 25 || age > 100) {
                              return "Age must be between 25 and 100";
                            }
                            return null;
                          },
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 3,
                        child: _buildTextField(
                          controller: _mobileController,
                          label: "Contact Number",
                          icon: Icons.phone_outlined,
                          keyboardType: TextInputType.phone,
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return "Please enter contact number";
                            }
                            if (!RegExp(r'^\d{10}$').hasMatch(value)) {
                              return "Please enter a valid 10-digit number";
                            }
                            return null;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    "Availability Schedule",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.blue[800],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey[300]!),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Select Available Days",
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey[800],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8.0,
                          runSpacing: 8.0,
                          children: List.generate(allDays.length, (index) {
                            return GestureDetector(
                              onTap: () {
                                setState(() {
                                  daySelection[index] = !daySelection[index];
                                  if (!daySelection[index]) {
                                    _selectedDates.removeWhere(
                                      (date) =>
                                          DateFormat('EEEE').format(date) ==
                                          allDays[index],
                                    );
                                  }
                                });
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 16,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      daySelection[index]
                                          ? Colors.blue[500]
                                          : Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color:
                                        daySelection[index]
                                            ? Colors.blue[500]!
                                            : Colors.grey[300]!,
                                  ),
                                ),
                                child: Text(
                                  allDays[index],
                                  style: TextStyle(
                                    fontSize: 14,
                                    color:
                                        daySelection[index]
                                            ? Colors.white
                                            : Colors.grey[800],
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          "Select Available Dates",
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey[800],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _buildCalendar(),
                        const SizedBox(height: 24),
                        Text(
                          "Select Available Time Slots",
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey[800],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Column(
                          children: List.generate(3, (rowIndex) {
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8.0),
                              child: Row(
                                children: List.generate(4, (colIndex) {
                                  int index = rowIndex * 4 + colIndex;
                                  final slotTime = allSlots[index];
                                  final now = DateTime.now();

                                  bool isTodaySelected = _selectedDates.any(
                                    (d) =>
                                        d.year == _today.year &&
                                        d.month == _today.month &&
                                        d.day == _today.day,
                                  );
                                  bool isPastSlot = false;
                                  if (isTodaySelected) {
                                    final slotDateTime = _parseTimeSlot(
                                      slotTime,
                                      _today,
                                    );
                                    isPastSlot = slotDateTime.isBefore(now);
                                  }

                                  return Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        right: colIndex < 3 ? 8.0 : 0,
                                      ),
                                      child: GestureDetector(
                                        onTap:
                                            isPastSlot
                                                ? null
                                                : () {
                                                  setState(() {
                                                    slotSelection[index] =
                                                        !slotSelection[index];
                                                  });
                                                },
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 200,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color:
                                                slotSelection[index]
                                                    ? Colors.blue[500]
                                                    : Colors.white,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color:
                                                  isPastSlot
                                                      ? Colors.grey[200]!
                                                      : slotSelection[index]
                                                      ? Colors.blue[500]!
                                                      : Colors.grey[300]!,
                                            ),
                                          ),
                                          child: Center(
                                            child: Text(
                                              slotTime,
                                              style: TextStyle(
                                                fontSize: 14,
                                                color:
                                                    isPastSlot
                                                        ? Colors.grey[400]
                                                        : slotSelection[index]
                                                        ? Colors.white
                                                        : Colors.grey[800],
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: ElevatedButton(
              onPressed: _isLoading ? null : registerDoctor,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue[500],
                disabledBackgroundColor: Colors.blue[200],
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 3,
              ),
              child:
                  _isLoading
                      ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                      : const Text(
                        "Submit Registration",
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: Colors.blue[600]),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.grey[300]!),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.blue[600]!, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.red[700]!, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.red[700]!, width: 2),
        ),
        labelStyle: TextStyle(color: Colors.grey[600]),
        contentPadding: const EdgeInsets.symmetric(
          vertical: 16,
          horizontal: 12,
        ),
      ),
      validator: validator,
      style: TextStyle(color: Colors.grey[800], fontWeight: FontWeight.w500),
    );
  }

  Widget _buildCalendar() {
    final firstDayOfMonth = DateTime(
      _currentMonth.year,
      _currentMonth.month,
      1,
    );
    final daysInMonth =
        DateTime(_currentMonth.year, _currentMonth.month + 1, 0).day;
    final firstDayWeekday = firstDayOfMonth.weekday % 7; // Sunday as 0

    List<String> selectedDays = [];
    for (int i = 0; i < allDays.length; i++) {
      if (daySelection[i]) {
        selectedDays.add(allDays[i]);
      }
    }

    int totalSlots = firstDayWeekday + daysInMonth;
    int weeks = (totalSlots / 7).ceil();

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios, size: 16),
                onPressed: () {
                  setState(() {
                    _currentMonth = DateTime(
                      _currentMonth.year,
                      _currentMonth.month - 1,
                      1,
                    );
                  });
                },
              ),
              Text(
                DateFormat('MMMM yyyy').format(_currentMonth),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.arrow_forward_ios, size: 16),
                onPressed: () {
                  setState(() {
                    _currentMonth = DateTime(
                      _currentMonth.year,
                      _currentMonth.month + 1,
                      1,
                    );
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: const [
              SizedBox(
                width: 40,
                child: Center(
                  child: Text(
                    'Sun',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                child: Center(
                  child: Text(
                    'Mon',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                child: Center(
                  child: Text(
                    'Tue',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                child: Center(
                  child: Text(
                    'Wed',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                child: Center(
                  child: Text(
                    'Thu',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                child: Center(
                  child: Text(
                    'Fri',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                child: Center(
                  child: Text(
                    'Sat',
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            children: List.generate(weeks, (weekIndex) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 4.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: List.generate(7, (dayIndex) {
                    int dayOffset =
                        weekIndex * 7 + dayIndex - firstDayWeekday + 1;
                    if (dayOffset <= 0 || dayOffset > daysInMonth) {
                      return const SizedBox(width: 40, height: 40);
                    }

                    final currentDate = DateTime(
                      _currentMonth.year,
                      _currentMonth.month,
                      dayOffset,
                    );
                    final dayName = DateFormat('EEEE').format(currentDate);
                    final isSelectable = selectedDays.contains(dayName);
                    final isPastDate = currentDate.isBefore(
                      DateTime(_today.year, _today.month, _today.day),
                    );
                    final isToday =
                        currentDate.day == _today.day &&
                        currentDate.month == _today.month &&
                        currentDate.year == _today.year;
                    final isSelectableToday = isToday && _hasFutureSlotsToday();
                    final isSelected = _selectedDates.any(
                      (d) =>
                          d.day == currentDate.day &&
                          d.month == currentDate.month &&
                          d.year == currentDate.year,
                    );

                    return GestureDetector(
                      onTap:
                          (isSelectable && !isPastDate) || isSelectableToday
                              ? () {
                                setState(() {
                                  if (isSelected) {
                                    _selectedDates.removeWhere(
                                      (d) =>
                                          d.day == currentDate.day &&
                                          d.month == currentDate.month &&
                                          d.year == currentDate.year,
                                    );
                                  } else {
                                    _selectedDates.add(currentDate);
                                  }
                                });
                              }
                              : null,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Container(
                          decoration: BoxDecoration(
                            color:
                                isSelected
                                    ? Colors.blue[500]
                                    : Colors.transparent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  (isSelectable && !isPastDate) ||
                                          isSelectableToday
                                      ? Colors.grey[400]!
                                      : Colors.grey[200]!,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              '$dayOffset',
                              style: TextStyle(
                                color:
                                    isSelected
                                        ? Colors.white
                                        : isPastDate && !isSelectableToday
                                        ? Colors.grey[400]
                                        : isSelectable || isSelectableToday
                                        ? Colors.black
                                        : Colors.grey[400],
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              );
            }),
          ),
          const SizedBox(height: 10),
          Text(
            'Selected Dates: ${_selectedDates.map((d) => DateFormat('MMM d, yyyy').format(d)).join(', ')}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
